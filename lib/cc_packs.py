"""Packs: what an instance has turned on, and `claude-computer pack`. Loaded by bin/claude-computer and
bin/settings-build. The format is in docs/PACKS.md.

The first half is plain functions over a release folder and the instance's packs.toml: which packs there
are, which are on, which tools and plugins they bring. The second half is the command; `run(args, cmd)`
takes the parsed flags and the bin/claude-computer module (`cmd`), as cc_setup does, and reuses its
wrappers, settings build, plugin move and doctor rows instead of copying them.

A pack never sets a secret and never reads one: presence comes from cc._state, which does not decrypt.
Homebrew packages are installed only after a yes. Every step says done, skipped, needs you or failed.
"""

from __future__ import annotations

import contextlib
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tomllib
from pathlib import Path

import cc
import contracts

PLUGIN_PREFIX = "operator-"
DONE, SKIPPED, NEEDS, FAILED = "done", "skipped", "needs you", "failed"
_ENABLED = re.compile(r"^enabled[ \t]*=[ \t]*\[[^\]]*\]", re.M)


# ---------------------------------------------------------------- the release's packs


def catalog(root: Path) -> dict[str, contracts.Read]:
    """Every pack in a release folder: its name and what read_pack_manifest made of its PACK.toml."""
    out: dict[str, contracts.Read] = {}
    folder = Path(root) / "packs"
    if folder.is_dir():
        for p in sorted(folder.iterdir()):
            if p.is_dir() and (p / "PACK.toml").is_file():
                out[p.name] = contracts.read_pack_manifest(p / "PACK.toml")
    return out


def closure(cat: dict[str, contracts.Read], name: str) -> list[str]:
    """`name` and every pack it needs, the needed ones first. A pack that is missing, a manifest that is
    broken and a circle of packs that need each other are errors."""
    order: list[str] = []
    state: dict[str, int] = {}

    def visit(n: str, trail: list[str]) -> None:
        r = cat.get(n)
        if r is None:
            if trail:
                raise cc.CCError(cc.EX_CONFIG, f"pack {trail[-1]} needs pack {n}, which this release does not have")
            raise cc.CCError(cc.EX_USAGE, f"no pack called {n} (packs: {', '.join(cat) or 'none'})")
        if not r.ok:
            raise cc.CCError(cc.EX_CONFIG, f"pack {n} cannot be read: {r.reason}")
        if state.get(n) == 1:
            raise cc.CCError(cc.EX_FAIL, "packs need each other in a circle: " + " → ".join([*trail[trail.index(n):], n]))
        if state.get(n) == 2:
            return
        state[n] = 1
        for dep in r.data["needs"]["packs"]:
            visit(dep, [*trail, n])
        state[n] = 2
        order.append(n)

    visit(name, [])
    return order


def executables(folder: Path) -> list[Path]:
    if not folder.is_dir():
        return []
    return sorted(p for p in folder.iterdir() if p.is_file() and not p.name.startswith(".") and os.access(p, os.X_OK))


def tool_paths(root: Path, names: list[str]) -> dict[str, Path]:
    """{tool name: path} for the tools of the packs in `names` that the release has. The first pack to
    name a tool keeps it; the core's tools are the caller's to put first."""
    out: dict[str, Path] = {}
    for n in names:
        for p in executables(Path(root) / "packs" / n / "bin"):
            out.setdefault(p.name, p)
    return out


def marketplace_plugins(root: Path) -> dict[str, str]:
    """{plugin name: source} from the release's marketplace.json."""
    try:
        m = json.loads((Path(root) / ".claude-plugin" / "marketplace.json").read_text())
        return {e["name"]: e["source"] for e in m["plugins"]}
    except (OSError, ValueError, KeyError, TypeError):
        return {}


def pack_plugins(root: Path, names: list[str]) -> list[tuple[str, str]]:
    """[(plugin name, plugin version)] for the packs in `names` whose plugin the marketplace lists."""
    listed = marketplace_plugins(root)
    out = []
    for n in names:
        pn = PLUGIN_PREFIX + n
        if pn not in listed:
            continue
        try:
            version = json.loads((Path(root) / listed[pn] / ".claude-plugin" / "plugin.json").read_text())["version"]
        except (OSError, ValueError, KeyError, TypeError):
            continue
        out.append((pn, str(version)))
    return out


# ---------------------------------------------------------------- what the instance has on


def packs_toml() -> Path:
    return cc.home_path("packs.toml")


def read_enabled(path: Path | None = None) -> contracts.Read:
    """The packs the instance turned on, in the order listed. data: [name]. A missing file is none."""
    p = Path(path) if path else packs_toml()
    text, early = contracts._load_text(p)
    if early:
        return contracts.Read(early.status, [], early.reason)
    try:
        doc = tomllib.loads(text)
    except tomllib.TOMLDecodeError as e:
        return contracts.Read(contracts.BROKEN, [], f"{p.name}: {e}")
    names = doc.get("enabled", [])
    if not isinstance(names, list) or not all(isinstance(n, str) and contracts.PACK_SLUG.match(n) for n in names):
        return contracts.Read(contracts.BROKEN, [], f"{p.name}: enabled must be a list of pack names")
    if len(set(names)) != len(names):
        return contracts.Read(contracts.BROKEN, [], f"{p.name}: enabled lists a pack twice")
    return contracts.Read(contracts.OK, list(names))


def enabled_names() -> list[str]:
    """The enabled packs, or none when packs.toml is missing or unreadable (doctor says which)."""
    r = read_enabled()
    return r.data if r.ok else []


def write_enabled(names: list[str], template: Path | None = None) -> None:
    """Set `enabled` in packs.toml by editing the text, so your comments stay. A file that is not there
    is made from the release's template. Refuses to write what it could not read back."""
    p = packs_toml()
    if p.is_file():
        text = p.read_text(encoding="utf-8")
    elif template is not None and template.is_file():
        text = template.read_text(encoding="utf-8")
    else:
        text = "enabled = []\n"
    line = "enabled = [" + ", ".join(json.dumps(n) for n in names) + "]"
    text = _ENABLED.sub(lambda _m: line, text, count=1) if _ENABLED.search(text) else text.rstrip("\n") + "\n\n" + line + "\n"
    try:
        back = tomllib.loads(text).get("enabled")
    except tomllib.TOMLDecodeError:
        back = None
    if back != names:
        raise cc.CCError(cc.EX_FAIL, f"could not edit {p} safely: set enabled = {json.dumps(names)} by hand")
    contracts.atomic_write(p, text)


# ---------------------------------------------------------------- needs


def brew_installed(name: str) -> bool | None:
    """Whether Homebrew has a package; None when brew is not installed."""
    if not shutil.which("brew"):
        return None
    r = subprocess.run(["brew", "list", "--versions", name.rsplit("/", 1)[-1]], capture_output=True, text=True, check=False)
    return r.returncode == 0 and bool(r.stdout.strip())


def secret_state(dotted: str) -> str:
    """set | missing | unencrypted | unreadable for name.field, from the store's own layout, never decrypted."""
    name, field = dotted.split(".", 1)
    try:
        s = cc._state(name, field)
    except FileNotFoundError:
        return "missing"
    except (OSError, UnicodeDecodeError):
        return "unreadable"
    return {"enc": "set", "plain": "unencrypted"}.get(s, "missing")


def set_command(dotted: str) -> str:
    return f"secrets set {dotted}"


def ask(question: str, yes: bool) -> bool:
    """A yes from --yes or from a terminal; no terminal and no --yes is a no, never a guess."""
    if yes:
        return True
    if not sys.stdin.isatty():
        return False
    return input(f"{question} [y/N] ").strip().lower() in ("y", "yes")


# ---------------------------------------------------------------- the command


class Report:
    def __init__(self, title: str, json_mode: bool) -> None:
        self.title, self.json_mode = title, json_mode
        self.steps: list[dict] = []
        self.needs: list[str] = []
        self.undo = ""
        if not json_mode:
            print(title, flush=True)

    def step(self, name: str, status: str, detail: str) -> None:
        self.steps.append({"name": name, "status": status, "detail": detail})
        if not self.json_mode:
            first, *rest = detail.splitlines() or [""]
            print(f"  {status:<9} {name:<10} {first}", flush=True)
            for line in rest:
                print(f"  {'':<9} {'':<10} {line}", flush=True)

    def need(self, text: str) -> None:
        self.needs.append(text)

    def finish(self, ok: bool) -> int:
        if self.json_mode:
            print(json.dumps({"ok": ok, "steps": self.steps, "needs_you": self.needs, "undo": self.undo}, indent=2))
        else:
            if self.needs:
                print(f"\nNeeds you ({len(self.needs)}):")
                for i, n in enumerate(self.needs, 1):
                    print(f"  {i}. {n}")
            if self.undo:
                print(f"\nTo undo: {self.undo}")
        return cc.EX_OK if ok else cc.EX_FAIL


class Packs:
    def __init__(self, cmd, args) -> None:
        self.cmd, self.args = cmd, args
        self.json = bool(getattr(args, "json", False))
        self.tag = cmd.current_tag()
        if not self.tag:
            raise cc.CCError(cc.EX_CONFIG, "not installed: run claude-computer install")
        self.root = Path(os.path.realpath(cmd.CURRENT))
        self.cat = catalog(self.root)

    # ---- helpers

    def need_instance(self) -> None:
        if not cc.HOME.is_dir():
            raise cc.CCError(cc.EX_CONFIG, f"no instance at {cc.HOME}: claude-computer setup makes it")
        r = read_enabled()
        if r.status == contracts.BROKEN:
            raise cc.CCError(cc.EX_CONFIG, f"{r.reason}: fix packs.toml first")

    def captured(self, fn) -> tuple[bool, str]:
        """Run one of bin/claude-computer's steps, which print their own lines, and return (ok, what it said)."""
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            ok = fn()
        return bool(ok), "; ".join(line.split(": ", 1)[-1] for line in buf.getvalue().strip().splitlines())

    def after_change(self, rep: Report) -> bool:
        """Wrappers, settings and plugins follow packs.toml, the way every switch of release does."""
        names = self.cmd.write_wrappers()
        rep.step("tools", DONE, f"{len(names)} wrappers in {self.cmd.BIN}")
        ok, out = self.captured(self.cmd.build_settings)
        rep.step("settings", DONE if ok else FAILED, out or "built")
        if not ok:
            rep.need("settings were not built: settings-build --check shows why; settings-build --adopt keeps edits made in the file")
        if shutil.which("claude"):
            moved, out = self.captured(self.cmd.move_plugin)
            rep.step("plugin", DONE if moved else FAILED, out)
            if not moved:
                rep.need("Claude's plugin was not moved: claude-computer install repairs it, and says why if it cannot")
            ok = ok and moved
        else:
            rep.step("plugin", SKIPPED, "claude is not installed; claude-computer install adds the plugins once it is")
        return ok

    # ---- list

    def list(self) -> int:
        on = read_enabled()
        names = on.data if on.ok else []
        rows = []
        for n, r in self.cat.items():
            rows.append({"name": n, "enabled": n in names, "status": r.status, "version": r.data.get("version", "") if r.data else "",
                         "summary": r.data.get("summary", "") if r.data else "", "reason": r.reason})
        for n in names:
            if n not in self.cat:
                rows.append({"name": n, "enabled": True, "status": "missing", "version": "", "summary": "", "reason": f"not in {self.tag}"})
        if self.json:
            print(json.dumps({"release": self.tag, "packs_toml": on.status, "packs": rows}, indent=2))
            return cc.EX_OK
        if not rows:
            print(f"{self.tag} has no packs")
            return cc.EX_OK
        w = max(len(r["name"]) for r in rows)
        for r in rows:
            note = "" if r["status"] == contracts.OK else f"  ({r['status']}: {r['reason']})"
            print(f"{r['name']:<{w}}  {'on ' if r['enabled'] else 'off'}  {r['version']:<8} {r['summary']}{note}")
        if on.status == contracts.BROKEN:
            print(f"packs.toml: {on.reason}", file=sys.stderr)
        return cc.EX_OK

    # ---- add

    def add(self, name: str) -> int:
        self.need_instance()
        order = closure(self.cat, name)
        have = enabled_names()
        fresh = [n for n in order if n not in have]
        rep = Report(f"claude-computer pack add {name}", self.json)
        for n in order:
            if n in have:
                rep.step(n, SKIPPED, "already on")
        brew_missing: list[str] = []
        for n in fresh:
            needs = self.cat[n].data["needs"]
            for b in needs["brew"]:
                if brew_installed(b) is not True and b not in brew_missing:
                    brew_missing.append(b)
        ok = True
        if brew_missing:
            if not shutil.which("brew"):
                rep.step("brew", NEEDS, f"Homebrew is not installed; the packs want: {', '.join(brew_missing)}")
                rep.need("install Homebrew (https://brew.sh), then: brew install " + " ".join(brew_missing))
            elif ask(f"Install with Homebrew: {', '.join(brew_missing)}?", bool(self.args.yes)):
                r = subprocess.run(["brew", "install", *brew_missing], check=False)
                if r.returncode == 0:
                    rep.step("brew", DONE, f"installed {', '.join(brew_missing)}")
                else:
                    ok = False
                    rep.step("brew", FAILED, f"brew install {' '.join(brew_missing)} exited {r.returncode}")
                    rep.need("brew install " + " ".join(brew_missing))
            else:
                rep.step("brew", NEEDS, f"not installed: {', '.join(brew_missing)}")
                rep.need("brew install " + " ".join(brew_missing))
        elif fresh:
            rep.step("brew", SKIPPED, "nothing to install")
        for n in fresh:
            needs = self.cat[n].data["needs"]
            gone = [s for s in needs["secrets"] if secret_state(s) != "set"]
            if gone:
                rep.step("secrets", NEEDS, f"{n}: not set: {', '.join(gone)}")
                for s in gone:
                    rep.need(f"{set_command(s)}   (you type the value; it is never passed on a command line)")
            elif needs["secrets"]:
                rep.step("secrets", DONE, f"{n}: {', '.join(needs['secrets'])} are set")
            for a in needs["accounts"]:
                rep.step("accounts", SKIPPED, f"{n}: not checked: you need {a}")
        if fresh:
            write_enabled([*have, *fresh], self.root / "templates" / "instance" / "packs.toml")
            rep.step("packs.toml", DONE, f"on: {', '.join([*have, *fresh])}")
        ok = self.after_change(rep) and ok
        for n in order:  # a pack that is already on gets its jobs again: installing one is safe to repeat
            for job in self.cat[n].data["jobs"]:
                ok = self.install_job(rep, n, job) and ok
        rep.undo = f"claude-computer pack remove {name}" + ("" if len(fresh) < 2 else f" (and {', '.join(x for x in fresh if x != name)} if you do not need them)")
        return rep.finish(ok)

    def install_job(self, rep: Report, pack: str, job: dict) -> bool:
        exe = self.root / "bin" / "schedule"
        if not exe.is_file():
            rep.step("job", FAILED, f"{job['name']}: this release has no schedule")
            return False
        r = self.cmd.run([str(exe), "define", job["name"], job["schedule"], job["command"]], env=self.cmd.clean_env())
        if r.returncode == 0:
            rep.step("job", DONE, f"{job['name']} ({job['schedule']}); record it in machines/<host>.md")
            return True
        rep.step("job", FAILED, f"{job['name']}: {self.cmd.tail(r)}")
        rep.need(f"the job {job['name']} was not installed: schedule define {job['name']} {job['schedule']} '{job['command']}'")
        return False

    # ---- remove

    def remove(self, name: str) -> int:
        self.need_instance()
        have = enabled_names()
        if name not in have:
            print(f"{name} is not on: nothing to do")
            return cc.EX_OK
        needed_by = [n for n in have if n != name and n in self.cat and self.cat[n].ok and name in self.cat[n].data["needs"]["packs"]]
        if needed_by:
            raise cc.CCError(cc.EX_FAIL, f"{', '.join(needed_by)} need{'s' if len(needed_by) == 1 else ''} {name}: "
                                         f"claude-computer pack remove {' '.join(needed_by)} first")
        rep = Report(f"claude-computer pack remove {name}", self.json)
        ok = True
        manifest = self.cat.get(name)
        for job in (manifest.data["jobs"] if manifest and manifest.data else []):
            exe = self.root / "bin" / "schedule"
            r = self.cmd.run([str(exe), "remove", job["name"]], env=self.cmd.clean_env()) if exe.is_file() else None
            if r is not None and r.returncode == 0:
                rep.step("job", DONE, f"removed {job['name']}")
            else:
                ok = False
                rep.step("job", FAILED, f"{job['name']}: schedule remove failed")
        write_enabled([n for n in have if n != name])
        rep.step("packs.toml", DONE, f"{name} off")
        ok = self.after_change(rep) and ok
        if shutil.which("claude"):
            pid = f"{PLUGIN_PREFIX}{name}@{self.cmd.plugin_info(self.root)[0]}"
            r = self.cmd.claude("uninstall", pid, "--scope", "user")
            if r.returncode == 0:
                rep.step("plugin", DONE, f"uninstalled {pid}")
            else:
                rep.step("plugin", SKIPPED, f"{pid} was not installed in Claude Code" if "not installed" in (r.stderr + r.stdout).lower()
                         else f"could not uninstall {pid}: {self.cmd.tail(r)}")
        else:
            rep.step("plugin", SKIPPED, "claude is not installed")
        rep.step("left alone", SKIPPED, "Homebrew packages, secrets and the machine record: yours")
        rep.undo = f"claude-computer pack add {name}"
        return rep.finish(ok)

    # ---- doctor

    def doctor(self, only: str | None) -> int:
        c = self.cmd.Checks()
        on = read_enabled()
        if on.status == contracts.BROKEN:
            c.add("packs", self.cmd.PROBLEM, on.reason)
        names = on.data if on.ok else []
        if only:
            if only not in self.cat and only not in names:
                raise cc.CCError(cc.EX_USAGE, f"no pack called {only} (packs: {', '.join(self.cat) or 'none'})")
            if only not in names:
                c.add(only, self.cmd.UNKNOWN, "not on, so nothing to check (claude-computer pack add " + only + ")")
            names = [only] if only in names else []
        for row in checks(self.cmd, self.root, self.cat, names, all_on=on.data if on.ok else []):
            c.add(*row)
        if self.json:
            print(json.dumps({"ok": c.problems == 0, "release": self.tag, "checks": c.rows}, indent=2))
        else:
            if not c.rows:
                print("no packs are on")
            else:
                c.show()
        return cc.EX_FAIL if c.problems else cc.EX_OK


def checks(cmd, root: Path, cat: dict[str, contracts.Read], names: list[str], all_on: list[str] | None = None) -> list[tuple[str, str, str]]:
    """Doctor rows (id, status, detail) for each enabled pack: its place in the release, the packs, Homebrew
    packages and secrets it needs, its tools linked, its plugin, its jobs. Never ok by guessing."""
    OK_, BAD, UNK = cmd.OK, cmd.PROBLEM, cmd.UNKNOWN
    rows: list[tuple[str, str, str]] = []
    if not names:
        return rows
    all_on = all_on if all_on is not None else names
    tag = Path(root).name
    settings = None
    try:
        settings = json.loads(cmd.settings_file().read_text())
    except (OSError, ValueError):
        pass
    listed = cmd.plugin_versions() if shutil.which("claude") else None
    mkt = None
    try:
        mkt = cmd.plugin_info(root)[0]
    except cc.CCError:
        pass
    for n in names:
        r = cat.get(n)
        if r is None:
            rows.append((f"{n}", BAD, f"is on in packs.toml but not in {tag}: `claude-computer pack remove {n}`, or update to a release that has it"))
            continue
        if not r.ok:
            rows.append((n, BAD, f"PACK.toml: {r.reason}"))
            continue
        m = r.data
        rows.append((n, OK_, f"{m['version']} in {tag}"))
        for dep in m["needs"]["packs"]:
            rows.append((f"{n}/packs", OK_ if dep in all_on else BAD, f"needs {dep}: on" if dep in all_on else f"needs {dep}, which is off: claude-computer pack add {dep}"))
        for b in m["needs"]["brew"]:
            have = brew_installed(b)
            rows.append((f"{n}/brew", UNK if have is None else OK_ if have else BAD,
                         f"{b}: brew is not installed" if have is None else f"{b}: installed" if have else f"{b}: not installed: brew install {b}"))
        for s in m["needs"]["secrets"]:
            st = secret_state(s)
            rows.append((f"{n}/secret", {"set": OK_, "unreadable": UNK}.get(st, BAD),
                         {"set": f"{s}: set", "missing": f"{s}: not set: {set_command(s)}", "unencrypted": f"{s}: stored unencrypted: {set_command(s)} again",
                          "unreadable": f"{s}: the store could not be read"}[st]))
        for a in m["needs"]["accounts"]:
            rows.append((f"{n}/account", UNK, f"not checked: you need {a}"))
        tools = tool_paths(cmd.CURRENT, [n])
        bad = [t for t, p in tools.items() if not (cmd.BIN / t).is_file() or (cmd.BIN / t).read_text() != cmd.wrapper_text(t, p)]
        rows.append((f"{n}/tools", BAD if bad else OK_,
                     f"not linked or out of step: {', '.join(bad)}: run claude-computer install" if bad else f"{len(tools)} tools linked in {cmd.BIN}"))
        pn = PLUGIN_PREFIX + n
        if pn not in marketplace_plugins(root):
            rows.append((f"{n}/plugin", UNK, "this pack has no plugin"))
        else:
            pid = f"{pn}@{mkt}"
            if settings is None:
                rows.append((f"{n}/plugin", BAD, f"{cmd.settings_file()} is missing or unreadable: run settings-build"))
            elif (settings.get("enabledPlugins") or {}).get(pid) is not True:
                rows.append((f"{n}/plugin", BAD, f"{pid} is not enabled: run settings-build"))
            elif not shutil.which("claude"):
                rows.append((f"{n}/plugin", UNK, f"{pid} is enabled; claude is not installed to say more"))
            elif listed is None:
                rows.append((f"{n}/plugin", UNK, f"{pid} is enabled; `claude plugin list` did not answer"))
            elif pid not in listed:
                rows.append((f"{n}/plugin", BAD, f"{pid} is not installed in Claude Code: claude-computer install"))
            else:
                want = dict(pack_plugins(root, [n])).get(pn)
                rows.append((f"{n}/plugin", OK_ if listed[pid] == want else BAD,
                             f"{pid} {listed[pid]}" if listed[pid] == want else f"Claude Code has {pid} {listed[pid]}, {tag} has {want}: claude-computer install"))
        for job in m["jobs"]:
            label = f"local.claude-computer.{job['name']}"
            plist = Path.home() / "Library" / "LaunchAgents" / f"{label}.plist"
            if not shutil.which("launchctl"):
                rows.append((f"{n}/job", UNK, f"{job['name']}: launchctl is not here (launchd is macOS's)"))
            elif not plist.is_file():
                rows.append((f"{n}/job", BAD, f"{job['name']}: not installed: schedule define {job['name']} {job['schedule']} '{job['command']}'"))
            else:
                loaded = subprocess.run(["launchctl", "print", f"gui/{os.getuid()}/{label}"], capture_output=True, text=True, check=False).returncode == 0
                rows.append((f"{n}/job", OK_ if loaded else BAD, f"{job['name']}: loaded" if loaded else f"{job['name']}: written but not loaded: schedule define {job['name']} {job['schedule']} '{job['command']}'"))
    return rows


def run(args, cmd) -> int:
    action = args.action
    if action not in ("list", "add", "remove", "doctor"):
        raise cc.CCError(cc.EX_USAGE, "pack: say what to do: list, add NAME, remove NAME or doctor [NAME] "
                                      "(claude-computer --help)" if action is None else f"pack: unknown action {action}: list, add, remove or doctor")
    if action in ("add", "remove") and not args.name:
        raise cc.CCError(cc.EX_USAGE, f"pack {action}: which pack? (claude-computer pack list)")
    if action == "list" and args.name:
        raise cc.CCError(cc.EX_USAGE, "pack list takes no name")
    p = Packs(cmd, args)
    if action == "list":
        return p.list()
    if action == "add":
        return p.add(args.name)
    if action == "remove":
        return p.remove(args.name)
    return p.doctor(args.name)
