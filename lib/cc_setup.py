"""claude-computer setup: make your instance, or adopt the one you have. Loaded by bin/claude-computer.

`run(args, cmd)` takes the parsed flags and the bin/claude-computer module itself (`cmd`), so setup
reuses its settings build, plugin move and doctor instead of copying them. Each step returns
(status, detail) and says what it did; a refusal raises cc.CCError and stops everything. What only a
person can do (a sign-in, the paper backup key, FileVault) is collected, never attempted.
"""

from __future__ import annotations

import contextlib
import datetime
import io
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tomllib
from pathlib import Path

import cc

DONE, SKIPPED, NEEDS, FAILED = "done", "skipped", "needs you", "failed"
OK, NOT_CHECKED = "ok", "not checked"  # the packages step's parts: nothing to do, and could not tell
HOST_NAME = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]*$")
SLUG = re.compile(r"^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9._-]+$")
# Where each file of dotfiles/ goes (dotfiles/README.md is the same table, for people). gitconfig is not
# linked: it holds {{git_name}} and {{git_email}}, so it is a human step (see dotfiles()).
DOTFILES = {
    "zshrc": ".zshrc",
    "zshenv": ".zshenv",
    "ripgreprc": ".config/ripgrep/ripgreprc",
    "starship.toml": ".config/starship.toml",
    "ghostty.config": ".config/ghostty/config.ghostty",
    "herdr.toml": ".config/herdr/config.toml",
    "gitignore_global": ".gitignore_global",
    "editorconfig": ".editorconfig",
}
MAP_FILE = """---
host: {host}
role: client # client | server | build | nas | pi
kind: manager # manager (has a clone + Claude Code) | headless
os: {os}
brewfile_layers: {layers}
managed_by: self
age_recipient: # written by `secrets init`
updated: {date}
---

# {host}

Made by `claude-computer setup` from a read-only look at this Mac. Sections marked **(checked)** are parsed by `map-check`: one item per bullet, backticked. Record what you install, run or open here, in the same session (`machines/_example.md` shows each section filled in).

## Identity

- Hardware: {hardware}
- Homebrew: {brew}
- Purpose:

## Brew (checked)

Anything installed beyond the Brewfile layers named above (base: `Brewfile`; extras: `Brewfile.extras`).

## VS Code extensions (checked)

Beyond `vscode-extensions.txt`.

## launchd jobs (checked)

## Listening ports (checked)

## Keys

- Secrets: sops + age, this machine's key at `~/.config/sops/age/keys.txt` (mode 600); its public half is `age_recipient` above

## Sensitive locations

- `~/.config/sops/age/` — this machine's age key, which opens every secret in the store (mode 700/600)

## Notes
"""


class Report:
    def __init__(self, json_mode: bool) -> None:
        self.json_mode = json_mode
        self.steps: list[dict[str, str]] = []
        self.needs: list[str] = []
        self.suggestions: list[str] = []

    def step(self, name: str, status: str, detail: str) -> None:
        self.steps.append({"name": name, "status": status, "detail": detail})
        if not self.json_mode:
            first, *more = (detail or "").splitlines() or [""]
            print(f"  {status:<11} {name:<11} {first}", flush=True)
            for line in more:
                print(f"  {'':<11} {'':<11} {line}", flush=True)

    def need(self, what: str) -> None:
        if what not in self.needs:
            self.needs.append(what)


class Setup:
    def __init__(self, args, cmd) -> None:
        self.a, self.cmd = args, cmd
        self.home: Path = cc.HOME
        self.report = Report(args.json)
        self.interactive = not (args.non_interactive or args.json) and sys.stdin.isatty()
        self.host = ""
        self.system_host = cc.host()
        self.login: str | None = None
        self.gh_ok = False
        self.slug: str | None = None
        self.pushable = False
        self.touched: list[str] = []
        self.secrets_made = False
        self.layers = ["base"]  # the Brewfile layers this Mac uses; the machine record names them
        self.notes: list[str] = []  # what the packages step says without a status of its own

    # ------------------------------------------------------------ small things

    def sh(self, argv: list[str], timeout: int = 120, **kw) -> subprocess.CompletedProcess:
        try:
            return subprocess.run(argv, capture_output=True, text=True, check=False, timeout=timeout, **kw)
        except subprocess.TimeoutExpired:
            return subprocess.CompletedProcess(argv, 124, "", f"{argv[0]}: timed out")
        except OSError as e:
            return subprocess.CompletedProcess(argv, 127, "", str(e))

    def git(self, *args: str) -> subprocess.CompletedProcess:
        return self.sh(["git", "-C", str(self.home), *args])

    def tail(self, r: subprocess.CompletedProcess) -> str:
        return (r.stderr.strip() or r.stdout.strip() or f"exit {r.returncode}").splitlines()[-1]

    def ask(self, question: str, default_yes: bool) -> bool:
        if self.a.yes:
            return True
        answer = input(f"{question} [{'Y/n' if default_yes else 'y/N'}] ").strip().lower()
        return default_yes if not answer else answer in ("y", "yes")

    def captured(self, fn) -> tuple[object, str]:
        """Run one of bin/claude-computer's own functions, which print, and keep what it said."""
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            result = fn()
        return result, buf.getvalue().strip()

    def tilde(self, p: Path | str) -> str:
        s = str(p)
        h = str(Path.home())
        return "~" + s[len(h):] if s == h or s.startswith(h + "/") else s

    def is_instance(self, p: Path) -> bool:
        try:
            inst = tomllib.loads((p / "instance.toml").read_text()).get("instance")
        except (OSError, tomllib.TOMLDecodeError):
            return False
        return isinstance(inst, dict) and isinstance(inst.get("schema"), int)

    def installed(self) -> bool:
        return self.cmd.current_tag() is not None

    # ------------------------------------------------------------ the steps

    def step_host(self) -> tuple[str, str]:
        name = self.a.host or self.system_host
        if not HOST_NAME.match(name):
            raise cc.CCError(cc.EX_USAGE, f"not a usable machine name: {name!r} (letters, digits, . _ - only; --host NAME sets it)")
        self.host = name
        if self.interactive and not self.a.yes and not self.ask(f'This Mac is "{name}" in your instance: machines/{name}.md, and every commit is tagged [{name}]. Right?', True):
            raise cc.CCError(cc.EX_USAGE, "stopped; rename the Mac or pass --host NAME")
        note = "" if name == self.system_host else f' (the Mac itself says "{self.system_host}")'
        return DONE, f'this Mac is "{name}"{note}'

    def probe_github(self) -> None:
        self.gh_ok = bool(shutil.which("gh")) and self.sh(["gh", "auth", "status"], timeout=30).returncode == 0
        if self.gh_ok:
            r = self.sh(["gh", "api", "user", "--jq", ".login"], timeout=30)
            self.login = r.stdout.strip() or None if r.returncode == 0 else None
        self.slug = self.a.repo or (f"{self.login}/claude-computer" if self.login else None)

    def repo_visibility(self, slug: str) -> str | None:
        """PRIVATE / INTERNAL / PUBLIC, or None when the repo is not there or gh cannot say."""
        r = self.sh(["gh", "repo", "view", slug, "--json", "visibility", "--jq", ".visibility"], timeout=30)
        v = r.stdout.strip() if r.returncode == 0 else ""
        return v if v in ("PRIVATE", "INTERNAL", "PUBLIC") else None

    def copy_templates(self) -> int:
        src = cc.product_path("templates", "instance")
        if not src.is_dir():
            raise cc.CCError(cc.EX_CONFIG, f"this release has no templates/instance ({src})")
        n = 0
        for root, dirs, files in os.walk(src):
            rel = Path(root).relative_to(src)
            (self.home / rel).mkdir(parents=True, exist_ok=True)
            dirs.sort()
            for f in sorted(files):
                if f == ".DS_Store":
                    continue
                dest = self.home / rel / f
                shutil.copyfile(Path(root) / f, dest)
                # a release is read-only; your instance is yours (a script stays executable: the git hook)
                dest.chmod(0o755 if (Path(root) / f).stat().st_mode & 0o111 else 0o644)
                n += 1
        return n

    def fill_instance_toml(self) -> None:
        p = self.home / "instance.toml"
        text = p.read_text()
        for key, value in (("host", self.host), ("github", self.login or ""), ("created", datetime.date.today().isoformat())):
            text = re.sub(rf'^{key} = ""$', f'{key} = "{value}"', text, count=1, flags=re.M)
        p.write_text(text)

    def fill_ci_workflow(self) -> None:
        """Name the product's repository in the instance's CI, from the release's UPSTREAM file. Only a GitHub
        address is used; any other leaves the workflow asking for the repository variable CC_PRODUCT_REPO."""
        p = self.home / ".github" / "workflows" / "ci.yml"
        try:
            url = cc.product_path("UPSTREAM").read_text().strip()
        except OSError:
            return
        m = re.match(r"^(?:https://|ssh://git@|git@)github\.com[/:]([\w.-]+/[\w.-]+?)(?:\.git)?/?$", url)
        if m and p.is_file():
            p.write_text(re.sub(r'^(\s*PRODUCT_REPO: )""$', lambda x: f'{x.group(1)}"{m.group(1)}"', p.read_text(), count=1, flags=re.M))

    def ensure_identity(self) -> None:
        """git refuses to commit with no name and email; a new Mac has none until the dotfiles are linked."""
        if os.environ.get("GIT_AUTHOR_EMAIL") and os.environ.get("GIT_COMMITTER_EMAIL"):
            return
        if self.git("config", "user.email").stdout.strip() and self.git("config", "user.name").stdout.strip():
            return
        who = self.login or self.host
        self.git("config", "user.name", who)
        self.git("config", "user.email", f"{self.login}@users.noreply.github.com" if self.login else f"{self.host}@localhost")

    def first_commit(self, what: str) -> None:
        self.ensure_identity()
        self.git("add", "-A")
        r = self.git("commit", "-q", "-m", f"[{self.host}] setup: {what}")
        if r.returncode != 0:
            raise cc.CCError(cc.EX_FAIL, f"could not commit the instance: {self.tail(r)}")

    def ensure_hook(self) -> bool:
        """Point the instance's git at .githooks, where the secret scan is. True when something changed.

        Safe to run again: a hook already there is never overwritten, and a hooksPath already set stays.
        """
        hook = self.home / ".githooks" / "pre-commit"
        changed = False
        if not hook.exists():
            src = cc.product_path("templates", "instance", ".githooks", "pre-commit")
            if not src.is_file():
                return False
            hook.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src, hook)
            hook.chmod(0o755)
            changed = True
        if self.git("config", "--get", "core.hooksPath").stdout.strip() != ".githooks":
            self.git("config", "core.hooksPath", ".githooks")
            changed = True
        return changed

    def step_instance(self) -> tuple[str, str]:
        status, detail = self.make_instance()
        if status in (DONE, SKIPPED) and (self.home / ".git").exists() and self.ensure_hook():
            detail += "; secret scan on commits (core.hooksPath .githooks)"
        return status, detail

    def make_instance(self) -> tuple[str, str]:
        home = self.home
        if self.is_instance(home):
            if not (home / ".git").exists():
                self.git("init", "-q", "-b", "main")
                self.first_commit("adopt this instance")
                return DONE, f"adopted {self.tilde(home)} (it was not a git repo: made one)"
            return SKIPPED, f"adopted {self.tilde(home)}, an existing instance"
        if home.exists() and (not home.is_dir() or any(p.name != ".DS_Store" for p in home.iterdir())):
            raise cc.CCError(
                cc.EX_FAIL,
                f"{home} exists and is not a 1.0 instance (no instance.toml with an [instance] table). "
                "If it is a 0.x claude-computer clone, leave it alone: point CC_HOME at another folder for the new "
                "instance, or move the old one away first. setup never touches it.",
            )
        # Nothing at CC_HOME. Your repo may already exist on GitHub (a second Mac): use it, if it is private.
        if self.gh_ok and self.slug and not self.a.no_remote:
            vis = self.repo_visibility(self.slug)
            if vis == "PUBLIC":
                raise cc.CCError(cc.EX_FAIL, f"{self.slug} is a PUBLIC GitHub repo; an instance holds your secrets store and must be private. Make it private, or pass --repo for another one")
            if vis:
                tmp = home.parent / f".{home.name}.setup-tmp"
                if tmp.exists():
                    shutil.rmtree(tmp)
                r = self.sh(["gh", "repo", "clone", self.slug, str(tmp)], timeout=180)
                if r.returncode != 0:
                    raise cc.CCError(cc.EX_FAIL, f"could not clone {self.slug}: {self.tail(r)}")
                if self.is_instance(tmp):
                    if home.is_dir():
                        home.rmdir()
                    os.rename(tmp, home)
                    return DONE, f"cloned your instance from {self.slug}"
                has_commits = self.sh(["git", "-C", str(tmp), "rev-parse", "-q", "--verify", "HEAD"]).returncode == 0
                if has_commits:
                    shutil.rmtree(tmp)
                    raise cc.CCError(cc.EX_FAIL, f"{self.slug} exists but is not a 1.0 instance (no instance.toml with an [instance] table); not using it. Pass --repo for another repo")
                if home.is_dir():
                    home.rmdir()
                os.rename(tmp, home)  # an empty repo you made earlier: fill it
        home.mkdir(parents=True, exist_ok=True)
        n = self.copy_templates()
        self.fill_instance_toml()
        self.fill_ci_workflow()
        if not (home / ".git").exists():
            r = self.git("init", "-q", "-b", "main")
            if r.returncode != 0:
                raise cc.CCError(cc.EX_FAIL, f"git init failed: {self.tail(r)}")
        self.first_commit("the instance, from the product's templates")
        return DONE, f"made {self.tilde(home)} from the product's templates ({n} files), first commit"

    def step_remote(self) -> tuple[str, str]:
        if self.a.no_remote:
            return SKIPPED, "--no-remote: the instance stays local"
        origin = self.git("remote", "get-url", "origin")
        if origin.returncode == 0 and origin.stdout.strip():
            try:
                cc.refuse_public_repo(self.home)
            except cc.CCError as e:
                if e.code != cc.EX_TEMPFAIL:
                    raise
                self.report.need(f"could not read whether {origin.stdout.strip()} is private ({e}); run claude-computer setup again later, nothing was pushed")
                return NEEDS, f"origin {origin.stdout.strip()}: visibility not readable, not pushing"
            detail = f"origin {origin.stdout.strip()} is private or local"
            changed = False
        else:
            if not shutil.which("gh"):
                self.report.need("install the GitHub CLI (brew install gh), run gh auth login, then claude-computer setup again to make your private repo")
                return NEEDS, "gh is not installed: no remote made"
            if not self.gh_ok:
                self.report.need("sign in to GitHub: run gh auth login, then claude-computer setup again to make your private repo")
                return NEEDS, "gh is not signed in: no remote made"
            if not self.slug:
                self.report.need("could not read your GitHub login (gh api user): pass --repo OWNER/NAME")
                return NEEDS, "no GitHub login: no remote made"
            vis = self.repo_visibility(self.slug)
            if vis:
                self.report.need(f"{self.slug} already exists on GitHub but this instance is not connected to it: review it, then git -C {self.home} remote add origin <its url>")
                return NEEDS, f"{self.slug} exists ({vis.lower()}); not connecting it blindly"
            r = self.sh(["gh", "repo", "create", self.slug, "--private", "--source", str(self.home), "--remote", "origin"], timeout=120)
            if r.returncode != 0:
                self.report.need(f"make the private repo yourself: gh repo create {self.slug} --private --source {self.home} --remote origin")
                return FAILED, f"gh repo create {self.slug}: {self.tail(r)}"
            detail = f"made {self.slug} (private) and set it as origin"
            changed = True
        if self.git("rev-parse", "--abbrev-ref", "@{u}").returncode != 0:
            r = self.git("push", "-q", "-u", "origin", "HEAD")
            if r.returncode != 0:
                self.report.need(f"push the instance yourself, it needs a look: git -C {self.home} push -u origin HEAD ({self.tail(r)})")
                return NEEDS, detail + f"; first push failed: {self.tail(r)}"
            detail += "; pushed"
            changed = True
        self.pushable = True
        return (DONE if changed else SKIPPED), detail

    def probe(self) -> dict[str, str]:
        mac = platform.system() == "Darwin"
        sysctl = shutil.which("sysctl") or "/usr/sbin/sysctl"
        osv = self.sh(["sw_vers", "-productVersion"]).stdout.strip() if mac else ""
        chip = self.sh([sysctl, "-n", "machdep.cpu.brand_string"]).stdout.strip() if mac else platform.machine()
        model = self.sh([sysctl, "-n", "hw.model"]).stdout.strip() if mac else ""
        mem = self.sh([sysctl, "-n", "hw.memsize"]).stdout.strip() if mac else ""
        brew = self.sh(["brew", "--prefix"]).stdout.strip() if shutil.which("brew") else ""
        gb = f"{round(int(mem) / 2**30)} GB" if mem.isdigit() else ""
        return {
            "os": f"macOS {osv}" if osv else platform.system(),
            "hardware": ", ".join(x for x in (model, chip, gb) if x) or "unknown",
            "brew": brew or "not installed",
        }

    # ------------------------------------------------------------ packages

    def live(self, argv: list[str], **kw) -> int:
        """Run what takes a while with its own progress on the terminal; in --json, which prints only JSON, keep it back."""
        if self.report.json_mode:
            return self.sh(argv, timeout=3600, **kw).returncode
        try:
            return subprocess.run(argv, check=False, **kw).returncode
        except OSError:
            return 127

    def show(self, lines: list[str]) -> None:
        if not self.report.json_mode:
            for line in lines:
                print(f"    {line}", flush=True)

    def packages_mode(self) -> str:
        """yes | no | check | ask: --packages, else ask in a terminal, else check (report, change nothing)."""
        if self.a.packages:
            return self.a.packages
        return "ask" if self.interactive else "check"

    def decide(self, mode: str, question: str) -> bool:
        """Whether to change something: --packages yes says so, a terminal is asked (default no), the rest never."""
        if mode == "yes":
            return True
        return mode == "ask" and self.ask(question, False)

    def missing_formulae(self, path: Path) -> tuple[int, list[str]]:
        """(brew bundle check's exit code, what it says is missing) for one Brewfile."""
        r = self.sh(["brew", "bundle", "check", "--verbose", f"--file={path}"], timeout=300)
        names = [m.group(1) for m in re.finditer(r"(?:Formula|Cask|Tap)\s+(\S+)\s+needs to be installed", r.stdout + r.stderr)]
        if r.returncode != 0 and not names:
            names = [self.tail(r)]
        return r.returncode, names

    def part_brew(self, mode: str, path: Path, label: str) -> tuple[str, str]:
        if mode == "no":
            return SKIPPED, f"{label}: --packages no"
        if not shutil.which("brew"):
            self.report.need("install Homebrew (the installer does it: claude-computer install, or https://brew.sh), then claude-computer setup again")
            return NOT_CHECKED, f"{label}: Homebrew is not installed"
        if not path.is_file():
            return NOT_CHECKED, f"{label}: this release has no {path.name}"
        rc, names = self.missing_formulae(path)
        if rc == 0:
            return OK, f"{label}: everything in {path.name} is installed"
        listed = ", ".join(names)
        if mode == "check":
            self.report.need(f"install what {path.name} lists ({len(names)} missing): claude-computer setup in a terminal asks first, or claude-computer setup --packages yes installs it")
            return SKIPPED, f"{label}: {len(names)} missing, nothing installed: {listed}"
        self.show([f"{path.name}: {len(names)} to install: {listed}"])
        if not self.decide(mode, f"Install them with Homebrew (brew bundle install --file {self.tilde(path)})?"):
            return SKIPPED, f"{label}: {len(names)} missing, you chose not to install them"
        rc = self.live(["brew", "bundle", "install", f"--file={path}"], env={**os.environ, "HOMEBREW_BUNDLE_NO_LOCK": "1"})
        if rc != 0:
            self.report.need(f"brew bundle install --file {path} shows what failed; run it yourself, then claude-computer setup again")
            return FAILED, f"{label}: brew bundle install exited {rc}"
        return DONE, f"{label}: installed {len(names)} from {path.name}: {listed}"

    def part_extras(self, mode: str) -> tuple[str, str] | None:
        """Brewfile.extras: only ever offered in a terminal, and never taken by --yes."""
        path = cc.product_path("Brewfile.extras")
        if not path.is_file() or not shutil.which("brew"):
            return None
        rc, names = self.missing_formulae(path)
        if rc == 0:
            self.layers.append("extras")
            return OK, "extras: everything in Brewfile.extras is installed"
        if mode != "ask" or self.a.yes:
            self.notes.append("Brewfile.extras (optional apps and tools) is offered only in a terminal: brew bundle --file Brewfile.extras takes it")
            return None
        self.show([f"Brewfile.extras (optional apps and tools, for your taste): {len(names)} not installed: {', '.join(names)}"])
        if input(f"  Install them too (brew bundle install --file {self.tilde(path)})? [y/N] ").strip().lower() not in ("y", "yes"):
            self.notes.append("Brewfile.extras: optional, not installed; brew bundle --file Brewfile.extras takes it later")
            return None
        rc = self.live(["brew", "bundle", "install", f"--file={path}"], env={**os.environ, "HOMEBREW_BUNDLE_NO_LOCK": "1"})
        if rc != 0:
            return FAILED, f"extras: brew bundle install exited {rc}"
        self.layers.append("extras")
        return DONE, f"extras: installed {len(names)} from Brewfile.extras"

    def part_script(self, mode: str, name: str, label: str, what: str, needs_tool: str | None = None) -> tuple[str, str]:
        """setup-tools.sh and macos-defaults.sh: `--check` says whether anything is left (exit 1) and prints it."""
        if mode == "no":
            return SKIPPED, f"{label}: --packages no"
        exe = cc.product_path(name)
        if not exe.is_file():
            return NOT_CHECKED, f"{label}: this release has no {name}"
        if needs_tool and not shutil.which(needs_tool):
            return NOT_CHECKED, f"{label}: no {needs_tool} on this Mac"
        r = self.sh([str(exe), "--check"], timeout=300)
        if r.returncode == 0:
            return OK, f"{label}: {what} already done"
        if r.returncode != 1:
            return NOT_CHECKED, f"{label}: {name} --check exited {r.returncode}: {self.tail(r)}"
        if mode == "check":
            self.report.need(f"{label}: claude-computer setup in a terminal shows what {name} would do and asks first; {name} --dry-run shows it now")
            return SKIPPED, f"{label}: something to do, nothing run"
        self.show([f"{name} would:", *r.stdout.splitlines()])
        if not self.decide(mode, f"Run {name} (it does what is listed above)?"):
            return SKIPPED, f"{label}: something to do, you chose not to run it"
        rc = self.live([str(exe)])
        if rc != 0:
            self.report.need(f"{name} stopped (exit {rc}); run it yourself to see which step, then claude-computer setup again")
            return FAILED, f"{label}: {name} exited {rc}"
        return DONE, f"{label}: ran {name}"

    def record_layers(self) -> None:
        """Name the Brewfile layers in the machine record, the way map-check reads them. Layers are only ever added."""
        f = self.home / "machines" / f"{self.host}.md"
        if not f.is_file():
            return  # step_map writes the record with self.layers
        text = f.read_text()
        m = re.search(r"^brewfile_layers:[ \t]*\[([^\]]*)\]", text, re.M)
        have = [x.strip() for x in m.group(1).split(",") if x.strip()] if m else []
        want = have + [x for x in self.layers if x not in have]
        if m and want != have:
            f.write_text(text[: m.start()] + f"brewfile_layers: [{', '.join(want)}]" + text[m.end():])
            self.touched.append(f"machines/{self.host}.md")

    def step_packages(self) -> tuple[str, str]:
        mode = self.packages_mode()
        parts: list[tuple[str, str]] = [self.part_brew(mode, cc.product_path("Brewfile"), "core Brewfile")]
        extras = self.part_extras(mode) if parts[0][0] in (OK, DONE) else None
        if extras:
            parts.append(extras)
        parts.append(self.part_script(mode, "setup-tools.sh", "setup-tools", "the tools Homebrew cannot install are"))
        parts.append(self.part_script(mode, "macos-defaults.sh", "macOS settings", "every setting is", needs_tool="defaults"))
        self.record_layers()
        statuses = [st for st, _ in parts]
        for want in (FAILED, DONE, SKIPPED):
            if want in statuses:
                status = want
                break
        else:
            status = NOT_CHECKED if all(st == NOT_CHECKED for st in statuses) else OK
        return status, "\n".join([f"{st}: {detail}" for st, detail in parts] + self.notes)

    def step_map(self) -> tuple[str, str]:
        rel = f"machines/{self.host}.md"
        f = self.home / rel
        if f.is_file():
            return SKIPPED, f"{rel} is there"
        f.parent.mkdir(parents=True, exist_ok=True)
        info = self.probe()
        f.write_text(MAP_FILE.format(host=self.host, date=datetime.date.today().isoformat(), layers="[" + ", ".join(self.layers) + "]", **info))
        self.touched.append(rel)
        return DONE, f"wrote {rel}: {info['os']}, {info['hardware']}, Homebrew {info['brew']}"

    def machine_recipient(self) -> str:
        m = re.search(r"^age_recipient:[ \t]*(age1[a-z0-9]+)", (self.home / "machines" / f"{self.host}.md").read_text(), re.M)
        return m.group(1) if m else ""

    def key_pub(self) -> str:
        try:
            m = re.search(r"public key: (age1[a-z0-9]+)", Path(os.environ["SOPS_AGE_KEY_FILE"]).read_text())
        except OSError:
            return ""
        return m.group(1) if m else ""

    def step_secrets(self) -> tuple[str, str]:
        if self.host != self.system_host:
            self.report.need(f'secrets and map-check find machines/<name>.md by the Mac\'s own name: rename it to match ("sudo scutil --set LocalHostName {self.host}"), then run claude-computer setup again')
            return NEEDS, f'--host {self.host} is not the Mac\'s name ("{self.system_host}"): secrets not set up'
        missing = [t for t in ("age-keygen", "sops") if not shutil.which(t)]
        if missing:
            self.report.need(f"brew install age sops, then claude-computer setup again ({' and '.join(missing)} missing)")
            return NEEDS, f"{' and '.join(missing)} not installed: no key made"
        exe = str(cc.product_path("bin", "secrets"))
        store = cc.SECRETS_FILE.is_file()
        pub = self.key_pub()
        detail = ""
        if pub and pub == self.machine_recipient() and store:
            status = SKIPPED
            detail = "this Mac's key is recorded and the store exists"
        else:
            r = self.sh([exe, "init", *([] if store else ["--first"])], env=self.cmd.clean_env())
            if r.returncode != 0:
                return FAILED, f"secrets init: {self.tail(r)}"
            status = DONE
            detail = "made this Mac's age key and the encrypted store" if not store else "made this Mac's age key and recorded it"
            self.secrets_made = not store
        st = self.sh([exe, "status"], env=self.cmd.clean_env())
        if st.returncode == cc.EX_LOCKED and "recipient:  no" in st.stdout:
            self.report.need(f"let this Mac read your secrets: on a Mac that can already read the store, git pull && secrets admit {self.host}; then git pull here")
            detail += "; this Mac cannot read the store yet"
            status = NEEDS
        if not (self.home / "secrets" / "backup.pub").is_file():
            self.report.need("make the paper backup key, in a terminal of your own: secrets backup-key, then secrets backup-verify (without it, losing this Mac loses every secret)")
        if self.secrets_made:
            self.report.need("store your keys, in a terminal of your own: secrets set <name>.<field> for each service you use (secrets check lists the names)")
        return status, detail

    def step_dotfiles(self) -> tuple[str, str]:
        if self.a.no_dotfiles:
            return SKIPPED, "--no-dotfiles"
        if not self.installed():
            self.report.need("install the product (claude-computer install), then claude-computer setup again: dotfiles link into the installed release")
            return NEEDS, "the product is not installed: nothing linked"
        src_root = self.cmd.CURRENT / "dotfiles"
        today = datetime.date.today().strftime("%Y%m%d")
        home = Path.home()
        lines, linked, same, backed = [], 0, 0, 0
        for name, rel in DOTFILES.items():
            src, dest = src_root / name, home / rel
            if not src.is_file():
                lines.append(f"{name}: not in this release, left alone")
                continue
            if dest.is_symlink() and os.path.realpath(dest) == os.path.realpath(src):
                same += 1
                continue
            if os.path.lexists(dest):
                backup, n = dest.with_name(f"{dest.name}.backup-{today}"), 1
                while os.path.lexists(backup):
                    n += 1
                    backup = dest.with_name(f"{dest.name}.backup-{today}-{n}")
                os.rename(dest, backup)
                backed += 1
                lines.append(f"{self.tilde(dest)}: yours moved to {self.tilde(backup)}")
            dest.parent.mkdir(parents=True, exist_ok=True)
            os.symlink(src, dest)
            linked += 1
        gitconfig = home / ".gitconfig"
        if gitconfig.exists():
            lines.append("~/.gitconfig: yours is kept (dotfiles/gitconfig has the settings the product assumes)")
        else:
            self.report.need("write ~/.gitconfig: copy dotfiles/gitconfig from the current release, filling {{git_name}} and {{git_email}} with yours")
            lines.append("~/.gitconfig: needs your name and email")
        summary = f"{linked} linked, {same} already linked, {backed} moved to .backup-{today}"
        return (DONE if linked or backed else SKIPPED), "\n".join([summary, *lines])

    def step_settings(self) -> tuple[str, str]:
        if not self.installed():
            self.report.need("install the product (claude-computer install), then claude-computer setup again: settings are built by the installed release")
            return NEEDS, "the product is not installed: settings not built"
        ok, out = self.captured(self.cmd.build_settings)
        if not ok:
            self.report.need("settings were not built: settings-build --check shows why; settings-build --adopt keeps edits made in the file")
            return NEEDS, out.replace("settings: ", "")
        return (SKIPPED if "is current" in out else DONE), out.replace("settings: ", "") or "built"

    def step_plugin(self) -> tuple[str, str]:
        if not self.installed():
            self.report.need("install the product (claude-computer install), then claude-computer setup again: it adds Claude's plugin")
            return NEEDS, "the product is not installed: plugin not added"
        if not shutil.which("claude"):
            self.report.need("install Claude Code, then claude-computer install: it adds the plugin")
            return NEEDS, "claude is not installed: plugin not added"
        ok, out = self.captured(self.cmd.move_plugin)
        if not ok:
            self.report.need("Claude's plugin was not added: claude-computer install repairs it, and says why if it cannot")
            return NEEDS, out.replace("plugin: ", "")
        return DONE, out.replace("plugin: ", "")

    def step_protection(self) -> tuple[str, str]:
        if platform.system() != "Darwin":
            return SKIPPED, "not macOS: not checked"
        fv = self.sh(["fdesetup", "status"], timeout=20)
        fw = self.sh(["/usr/libexec/ApplicationFirewall/socketfilterfw", "--getglobalstate"], timeout=20)
        notes, bad = [], []
        if fv.returncode == 0 and "On" in fv.stdout:
            notes.append("FileVault on")
        elif fv.returncode == 0:
            bad.append("turn on FileVault: System Settings > Privacy & Security; keep the recovery key in your password manager yourself")
        else:
            notes.append("FileVault not checked")
        if fw.returncode == 0 and "enabled" in fw.stdout.lower():
            notes.append("firewall on")
        elif fw.returncode == 0:
            bad.append("turn on the firewall: System Settings > Network > Firewall")
        else:
            notes.append("firewall not checked")
        for b in bad:
            self.report.need(b)
        return (NEEDS if bad else DONE), "; ".join(notes + [b.split(":")[0] for b in bad])

    def step_map_check(self) -> tuple[str, str]:
        exe = cc.product_path("bin", "map-check")
        if not exe.is_file():
            return SKIPPED, "this release has no map-check: not checked"
        r = self.sh([str(exe), "--host", self.host], timeout=300, env=self.cmd.clean_env())
        last = (r.stdout.strip().splitlines() or [""])[-1]
        if r.returncode == 0:
            return DONE, last
        if r.returncode == 1:
            self.report.need("review what map-check found: map-check lists each item; fix the Mac or the map (machines/%s.md), in the same session" % self.host)
            return NEEDS, last
        return FAILED, f"map-check: {self.tail(r)}"

    def find_brains(self) -> list[Path]:
        home = Path.home()
        skip = {"Library", "node_modules", ".git"}
        own = os.path.realpath(self.home)
        found: list[Path] = []
        for root, dirs, files in os.walk(home):
            depth = len(Path(root).relative_to(home).parts)
            dirs[:] = sorted(d for d in dirs if d not in skip and not d.startswith(".") and os.path.realpath(os.path.join(root, d)) != own)
            if depth >= 3:
                dirs[:] = []
            if depth >= 1 and "CLAUDE.md" in files:
                found.append(Path(root))
                dirs[:] = []  # what is under a brain is part of it
        return found

    def step_brains(self) -> tuple[str, str]:
        reg = self.home / "brains.toml"
        try:
            known = {os.path.realpath(os.path.expanduser(b.get("path", ""))) for b in tomllib.loads(reg.read_text()).get("brain", [])}
        except (OSError, tomllib.TOMLDecodeError):
            known = set()
        new = [p for p in self.find_brains() if os.path.realpath(p) not in known]
        if not new:
            return SKIPPED, "no folder with a CLAUDE.md that brains.toml does not list"
        if not self.interactive:
            self.report.suggestions = [self.tilde(p) for p in new]
            return SKIPPED, f"{len(new)} suggestion(s), none added (never silently): run claude-computer setup in a terminal to choose\n" + "\n".join(f"suggest {self.tilde(p)}" for p in new)
        chosen: list[Path] = []
        if self.a.yes:
            chosen = new
        else:
            print(f"\n  {len(new)} folder(s) with a CLAUDE.md are not in brains.toml. y = add, n = skip, a = add this and all after, q = stop asking.")
            for i, p in enumerate(new):
                answer = input(f"  Add {self.tilde(p)}? [y/N/a/q] ").strip().lower()
                if answer == "a":
                    chosen += new[i:]
                    break
                if answer == "q":
                    break
                if answer in ("y", "yes"):
                    chosen.append(p)
        if not chosen:
            return SKIPPED, f"{len(new)} suggestion(s), none chosen"
        text = reg.read_text() if reg.is_file() else ""
        if text and not text.endswith("\n"):
            text += "\n"
        for p in chosen:
            text += f'\n[[brain]]\nname = "{p.name}"\npath = "{self.tilde(p)}"\n'
        reg.write_text(text)
        self.touched.append("brains.toml")
        return DONE, f"added {len(chosen)} to brains.toml: " + ", ".join(p.name for p in chosen)

    def step_commit(self) -> tuple[str, str]:
        said = []
        if self.touched:
            self.ensure_identity()
            self.git("add", "--", *self.touched)
            changed = self.git("diff", "--cached", "--name-only", "--", *self.touched).stdout.split()
            if changed:
                r = self.git("commit", "-q", "-m", f"[{self.host}] setup: {', '.join(changed)}", "--", *changed)
                if r.returncode != 0:
                    return FAILED, f"could not commit: {self.tail(r)}"
                said.append("committed")
        if self.git("remote", "get-url", "origin").returncode != 0:
            return (DONE if said else SKIPPED), "; ".join(said + ["no remote to push to"])
        if not self.pushable:
            return (DONE if said else SKIPPED), "; ".join(said + ["not pushed (see the remote step)"])
        ahead = self.git("rev-list", "--count", "@{u}..HEAD").stdout.strip()
        if ahead.isdigit() and int(ahead) == 0:
            return (DONE if said else SKIPPED), "; ".join(said + ["nothing to push"])
        r = self.git("push", "-q")
        if r.returncode != 0:
            self.report.need(f"push the instance: git -C {self.home} push ({self.tail(r)})")
            return NEEDS, "; ".join(said + [f"push failed: {self.tail(r)}"])
        return DONE, "; ".join(said + ["pushed"])

    def step_doctor(self) -> tuple[str, str]:
        checks = self.cmd.doctor_install()
        counts = {s: sum(r["status"] == s for r in checks.rows) for s in (self.cmd.OK, self.cmd.PROBLEM, self.cmd.UNKNOWN)}
        summary = f"{counts[self.cmd.OK]} ok, {counts[self.cmd.PROBLEM]} problem, {counts[self.cmd.UNKNOWN]} not checked"
        rows = [f"{r['status']}: {r['id']}: {r['detail']}" for r in checks.rows if r["status"] != self.cmd.OK]
        if checks.problems:
            self.report.need("claude-computer doctor reports problems (a new terminal usually fixes PATH); run it and follow what it says")
            return NEEDS, "\n".join([summary, *rows])
        return DONE, "\n".join([summary, *rows])

    # ------------------------------------------------------------ run

    def go(self) -> int:
        r = self.report
        if not r.json_mode:
            print(f"claude-computer setup — instance {self.tilde(self.home)}", flush=True)
        self.probe_github()
        steps = [
            ("host", self.step_host), ("instance", self.step_instance), ("remote", self.step_remote), ("packages", self.step_packages), ("map", self.step_map),
            ("secrets", self.step_secrets), ("dotfiles", self.step_dotfiles), ("settings", self.step_settings),
            ("plugin", self.step_plugin), ("protection", self.step_protection), ("map-check", self.step_map_check),
            ("brains", self.step_brains), ("commit", self.step_commit), ("doctor", self.step_doctor),
        ]
        failed = False
        for name, fn in steps:
            try:
                status, detail = fn()
            except cc.CCError:
                raise
            except (OSError, ValueError) as e:
                status, detail = FAILED, f"{type(e).__name__}: {e}"
            if status == FAILED:
                failed = True
            r.step(name, status, detail)
        if r.json_mode:
            print(json.dumps({"ok": not failed, "steps": r.steps, "needs_you": r.needs, "brain_suggestions": r.suggestions}, indent=2))
        else:
            print()
            if r.needs:
                print(f"Needs you ({len(r.needs)}):")
                for i, n in enumerate(r.needs, 1):
                    print(f"  {i}. {n}")
            else:
                print("Nothing needs you.")
        return cc.EX_FAIL if failed else cc.EX_OK


def run(args, cmd) -> int:
    if args.repo and args.no_remote:
        raise cc.CCError(cc.EX_USAGE, "--repo and --no-remote contradict each other")
    if args.repo and not SLUG.match(args.repo):
        raise cc.CCError(cc.EX_USAGE, f"--repo wants OWNER/NAME, not {args.repo!r}")
    return Setup(args, cmd).go()
