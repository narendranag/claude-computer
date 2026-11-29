"""Shared helpers for Python bin/ scripts. Mirrors lib/common.sh.

Import from a uv script with:
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "lib"))
    import cc
"""

from __future__ import annotations

import os
import re
import shutil
import socket
import subprocess
import sys
from pathlib import Path

EX_OK, EX_FAIL, EX_USAGE, EX_DEPS, EX_LOCKED, EX_CONFIG = 0, 1, 2, 3, 4, 5
EX_TEMPFAIL = 75  # try later: offline, a service busy (sysexits' EX_TEMPFAIL); nothing is wrong with the request
# Two roots, never one (see docs/DEV-GUIDELINES.md, "Two roots"):
#   PRODUCT  the release a tool runs from: bin/, lib/, templates/, claude/, packs/. Found from this
#            file's own location with symlinks resolved; $CC_PRODUCT is a development override.
#   HOME     your instance, the repo of your own data and config: machines/, secrets/, the
#            registry, the overlay. From $CC_HOME; default ~/claude-computer.
# A script reads a product file with product_path and an instance file with home_path.
PRODUCT = Path(os.environ.get("CC_PRODUCT") or Path(__file__).resolve().parent.parent)
HOME = Path(os.environ.get("CC_HOME") or Path.home() / "claude-computer")
# STATE is per-Mac state that never goes in git (summaries, the notify log): $CC_STATE, else
# $XDG_STATE_HOME/claude-computer, else ~/.local/state/claude-computer.
STATE = Path(
    os.environ.get("CC_STATE")
    or Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local" / "state") / "claude-computer"
)
SECRETS_FILE = Path(os.environ.get("CC_SECRETS_FILE") or HOME / "secrets" / "secrets.yaml")
# sops's macOS default is ~/Library/Application Support/sops/age/keys.txt; launchd jobs and
# hooks never read ~/.zshenv, so the one path is set here too (as lib/common.sh does).
os.environ.setdefault("SOPS_AGE_KEY_FILE", str(Path.home() / ".config" / "sops" / "age" / "keys.txt"))
_NAME = re.compile(r"^[A-Za-z0-9_-]+$")


class CCError(Exception):
    def __init__(self, code: int, msg: str):
        super().__init__(msg)
        self.code = code


def product_path(*parts: str) -> Path:
    """A path under the product root: product_path("templates", "vault")."""
    return PRODUCT.joinpath(*parts)


def home_path(*parts: str) -> Path:
    """A path under the instance root: home_path("secrets", "secrets.yaml")."""
    return HOME.joinpath(*parts)


def state_path(*parts: str) -> Path:
    """A path under the per-Mac state folder: state_path("summary", "mail.json")."""
    return STATE.joinpath(*parts)


def host() -> str:
    if shutil.which("scutil"):
        r = subprocess.run(["scutil", "--get", "LocalHostName"], capture_output=True, text=True, check=False)
        if r.returncode == 0 and r.stdout.strip():
            return r.stdout.strip()
    return socket.gethostname().split(".")[0]


def machine_file(name: str | None = None) -> Path:
    """The instance's file for a machine (default: this one): machines/<host>.md."""
    return home_path("machines", f"{name or host()}.md")


def _state(name: str, field: str) -> str:
    """enc | empty | plain | '' (absent) for <name>.<field>, read without decrypting.

    Mirrors cc_secrets_list in lib/common.sh: sops writes one key per line, values on one line.
    """
    top, ind = "", 0
    for line in SECRETS_FILE.read_text().splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if not line[0].isspace():
            top, ind = line.split(":", 1)[0], 0
            continue
        if top != name:
            continue
        cur = len(line) - len(line.lstrip(" "))
        ind = ind or cur
        if cur != ind:
            continue
        k, _, v = line.strip().partition(":")
        if k == field:
            v = v.strip()
            if v.startswith("ENC["):
                return "enc"
            return "empty" if v in ("", '""', "''") else "plain"
    return ""


def secret(name: str, field: str) -> str:
    """Decrypt one value, <name>.<field>, from secrets/secrets.yaml. Never an argument to anything."""
    if not (_NAME.match(name) and _NAME.match(field)):
        raise CCError(EX_USAGE, f"not a secret name: {name}.{field}")
    if not shutil.which("sops"):
        raise CCError(EX_DEPS, "missing dependency: sops")
    if not SECRETS_FILE.is_file():
        raise CCError(EX_CONFIG, f"no secrets store at {SECRETS_FILE}. See docs/SECRETS.md")
    state = _state(name, field)
    if state in ("", "empty"):
        raise CCError(EX_CONFIG, f"secret '{name}.{field}' is not set. A human runs: secrets set {name}.{field}")
    if state != "enc":
        raise CCError(EX_FAIL, f"secret '{name}.{field}' is stored unencrypted — see secrets/README.md")
    if not Path(os.environ["SOPS_AGE_KEY_FILE"]).is_file():
        raise CCError(EX_LOCKED, f"no age key at {os.environ['SOPS_AGE_KEY_FILE']}. Run: secrets init")
    r = subprocess.run(
        ["sops", "decrypt", "--extract", f'["{name}"]["{field}"]', str(SECRETS_FILE)],
        capture_output=True, text=True, check=False,
    )
    if r.returncode != 0:
        raise CCError(EX_LOCKED, f"this machine's age key can't open the store. On a manager: secrets admit {host()}")
    return r.stdout


def set_secret(name: str, field: str, value: str) -> None:
    """Store <name>.<field> through `secrets set --stdin`: value on stdin, then lock, commit and push."""
    if not (_NAME.match(name) and _NAME.match(field)):
        raise CCError(EX_USAGE, f"not a secret name: {name}.{field}")
    r = subprocess.run(
        [str(product_path("bin", "secrets")), "set", f"{name}.{field}", "--stdin"],
        input=value, capture_output=True, text=True, check=False,
    )
    if r.returncode != 0:
        raise CCError(r.returncode, f"secrets set {name}.{field} failed: {r.stderr.strip()}")


_GITHUB_ORIGIN = re.compile(r"^(?:(?:https?|ssh|git)://(?:[^@/]+@)?github\.com(?::\d+)?/|(?:[^@/]+@)?github\.com:)(.+?)/?$")
_repo_vis: dict[str, str | None] = {}


def refuse_public_repo(repo: str | Path) -> None:
    """Call before committing or pushing into a repo other than the one the script lives in.

    Origin on GitHub: PUBLIC raises EX_FAIL; a visibility that can't be read (offline, gh signed out or
    slow) raises EX_TEMPFAIL, try later; no gh raises EX_DEPS. No origin, a local-path origin or any host
    but github.com is allowed: there is nothing to ask. CC_ALLOW_PUBLIC_REPO=1 skips the check. One lookup
    per origin per run. Mirrors cc_refuse_public_repo in lib/common.sh.
    """
    if os.environ.get("CC_ALLOW_PUBLIC_REPO") == "1":
        return
    r = subprocess.run(["git", "-C", str(repo), "remote", "get-url", "origin"], capture_output=True, text=True, check=False)
    m = _GITHUB_ORIGIN.match(r.stdout.strip()) if r.returncode == 0 else None
    if not m:
        return
    slug = m.group(1).removesuffix(".git")
    if slug not in _repo_vis:
        if not shutil.which("gh"):
            raise CCError(EX_DEPS, "missing dependency: gh")
        try:
            g = subprocess.run(["gh", "repo", "view", slug, "--json", "visibility", "--jq", ".visibility"],
                               capture_output=True, text=True, check=False, timeout=15)
            v = g.stdout.strip() if g.returncode == 0 else ""
        except subprocess.TimeoutExpired:
            v = ""
        _repo_vis[slug] = v if v in ("PRIVATE", "INTERNAL", "PUBLIC") else None
    v = _repo_vis[slug]
    if v is None:
        raise CCError(EX_TEMPFAIL, f"could not read whether {slug} is public (offline, or gh signed out? see: gh auth status). Try again later")
    if v == "PUBLIC":
        raise CCError(EX_FAIL, f"{slug} (origin of {repo}) is a PUBLIC GitHub repo; refusing to commit or push there. "
                               "Make it private, or set CC_ALLOW_PUBLIC_REPO=1 for a run that means to publish")


def run_main(fn) -> None:
    """Run fn(); turn CCError into '<script>: msg' on stderr and its exit code."""
    try:
        sys.exit(fn() or 0)
    except CCError as e:
        print(f"{Path(sys.argv[0]).name}: {e}", file=sys.stderr)
        sys.exit(e.code)
    except KeyboardInterrupt:
        sys.exit(130)
