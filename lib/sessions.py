"""Live Claude sessions, and opening one: herdr, tmux, or neither (docs/CONSOLE.md, "Sessions").

Three backends, found in this order: herdr if `herdr agent list` answers, else tmux if a tmux server is
running, else none. `list_sessions` says what is running in a folder and what state it is in (herdr can
tell working, blocked and idle; tmux cannot, so its sessions are `unknown`). `open_session` starts
`claude` in a folder, in a new herdr tab or tmux window, with a brief as its first prompt. The brief is
always one argument of one command, never put through a shell. `cost_today` reads ccusage, when present.

Test hooks (a path to a stub executable, or a path that does not exist to switch a tool off):
CC_SESSIONS_HERDR, CC_SESSIONS_TMUX, CC_SESSIONS_CCUSAGE, CC_SESSIONS_CLAUDE.
"""

from __future__ import annotations

import json
import os
import re
import shlex
import shutil
import subprocess
import time
from pathlib import Path

import cc

SLOW = 20  # seconds a listing may take
STATES = ("working", "blocked", "idle", "unknown")
_HERDR_STATE = {"working": "working", "blocked": "blocked", "idle": "idle", "done": "idle"}
_cache: dict[str, tuple[float, dict]] = {}
COST_TTL = 60  # seconds ccusage's answer is kept


class SessionError(Exception):
    def __init__(self, code: int, msg: str):
        super().__init__(msg)
        self.code = code


# ---------------------------------------------------------------- tools


def tool(env: str, name: str) -> str | None:
    """The executable for `name`: the path in $env (a test stub; None if it is not runnable), else the PATH's."""
    p = os.environ.get(env)
    if p is not None:
        return p if Path(p).is_file() and os.access(p, os.X_OK) else None
    return shutil.which(name)


def _run(argv: list[str], timeout: int = SLOW) -> subprocess.CompletedProcess:
    try:
        return subprocess.run(argv, capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL, check=False)
    except (OSError, subprocess.TimeoutExpired) as e:
        raise SessionError(cc.EX_FAIL, f"{Path(argv[0]).name} did not answer ({type(e).__name__})") from e


def _herdr_agents(herdr: str) -> list[dict]:
    r = _run([herdr, "agent", "list"])
    if r.returncode != 0:
        raise SessionError(cc.EX_FAIL, f"herdr agent list failed ({r.returncode})")
    try:
        agents = json.loads(r.stdout)["result"]["agents"]
    except (ValueError, KeyError, TypeError) as e:
        raise SessionError(cc.EX_FAIL, "herdr agent list: an answer this tool does not know") from e
    return [a for a in agents if isinstance(a, dict) and a.get("agent") == "claude"]


def _probe() -> tuple[str, list[dict]]:
    """(the backend that answers, and herdr's Claude agents when it is herdr): herdr, tmux or none."""
    herdr = tool("CC_SESSIONS_HERDR", "herdr")
    if herdr:
        try:
            return "herdr", _herdr_agents(herdr)
        except SessionError:
            pass
    tmux = tool("CC_SESSIONS_TMUX", "tmux")
    if tmux:
        try:
            if _run([tmux, "list-sessions"]).returncode == 0:
                return "tmux", []
        except SessionError:
            pass
    return "none", []


def detect() -> str:
    return _probe()[0]


# ---------------------------------------------------------------- listing


def brain_for(folder: str, brains: list[dict]) -> str:
    """The registered brain whose folder is the nearest at or above `folder`, or ''."""
    here = Path(folder).resolve()
    best, best_len = "", -1
    for b in brains:
        d = Path(b["dir"]).resolve()
        if (here == d or d in here.parents) and len(d.parts) > best_len:
            best, best_len = b["name"], len(d.parts)
    return best


def list_sessions(brains: list[dict]) -> dict:
    """{backend, sessions: [{backend, id, name, folder, brain, state}], error}. Never raises."""
    backend, agents = _probe()
    out: dict = {"backend": backend, "sessions": [], "error": None}
    try:
        if backend == "herdr":
            for a in agents:
                folder = a.get("cwd") or a.get("foreground_cwd") or ""
                out["sessions"].append({
                    "backend": "herdr", "id": a.get("pane_id", ""), "name": a.get("name", ""), "folder": folder,
                    "brain": brain_for(folder, brains) if folder else "",
                    "state": _HERDR_STATE.get(str(a.get("agent_status")), "unknown"),
                    "workspace": str(a.get("workspace_id") or "")})
        elif backend == "tmux":
            r = _run([tool("CC_SESSIONS_TMUX", "tmux") or "", "list-panes", "-a", "-F",
                      "#{pane_id}\t#{pane_current_path}\t#{pane_current_command}\t#{window_id}\t#{window_name}"])
            for line in r.stdout.splitlines():
                parts = line.split("\t")
                if len(parts) < 5 or not Path(parts[2]).name.startswith("claude"):
                    continue
                out["sessions"].append({"backend": "tmux", "id": parts[0], "name": parts[4], "folder": parts[1],
                                        "brain": brain_for(parts[1], brains) if parts[1] else "", "state": "unknown"})
    except SessionError as e:
        out["error"] = str(e)
    return out


def cost_today(today: str) -> dict:
    """{status: ok|not_checked, cost, reason} for the local date `today` (YYYY-MM-DD), from ccusage; kept 60 s."""
    hit = _cache.get("cost")
    if hit and time.monotonic() - hit[0] < COST_TTL and hit[1].get("today") == today:
        return hit[1]
    exe = tool("CC_SESSIONS_CCUSAGE", "ccusage")
    res: dict = {"status": "not_checked", "cost": None, "today": today, "reason": "ccusage is not installed"}
    if exe:
        try:
            r = _run([exe, "daily", "--json", "--offline"], timeout=30)
            rows = json.loads(r.stdout)["daily"] if r.returncode == 0 else None
            if not isinstance(rows, list):
                raise ValueError("no daily rows")
            row = next((x for x in rows if isinstance(x, dict) and today in (x.get("period"), x.get("date"))), None)
            cost = float(row.get("totalCost", row.get("cost", 0)) or 0) if row else 0.0
            res = {"status": "ok", "cost": cost, "today": today, "reason": ""}
        except (SessionError, ValueError, KeyError, TypeError):
            res["reason"] = "ccusage did not give a usable answer"
    _cache["cost"] = (time.monotonic(), res)
    return res


# ---------------------------------------------------------------- opening


def agent_name(folder: Path, taken: set[str]) -> str:
    """A herdr agent name from the folder's: lowercase, a letter first, [a-z0-9_-], 32 characters at most."""
    base = re.sub(r"[^a-z0-9_-]+", "-", folder.name.lower()).strip("-_") or "session"
    if not base[0].isalpha():
        base = "s-" + base
    base = base[:28]
    name, n = base, 1
    while name in taken:
        n += 1
        name = f"{base}-{n}"
    return name


def _show(argv: list[str]) -> str:
    return shlex.join(Path(argv[0]).name if i == 0 else a for i, a in enumerate(argv))


def open_session(folder: str, brief: str, brains: list[dict] | None = None, dry_run: bool = False) -> dict:
    """Start Claude in `folder` with `brief`. {backend, id, name, folder, briefed, message, calls}. Raises SessionError.

    One session per folder: if Claude already runs there, nothing is opened and the error names it.
    With dry_run the listing is read, and the calls that would change anything are returned, not run.
    """
    d = Path(folder).expanduser()
    if not d.is_dir():
        raise SessionError(cc.EX_CONFIG, f"no folder {folder}")
    d = d.resolve()
    if not brief.strip():
        raise SessionError(cc.EX_USAGE, "the brief is empty")
    if brief.lstrip().startswith("-"):
        brief = " " + brief.lstrip()  # claude would take a leading dash for one of its own options
    info = list_sessions(brains or [])
    backend = info["backend"]
    if backend == "none":
        raise SessionError(cc.EX_DEPS, "no session backend: herdr is not answering and no tmux server is running")
    for s in info["sessions"]:
        if s["folder"] and Path(s["folder"]).resolve() == d:
            raise SessionError(cc.EX_FAIL, f"Claude already runs in {d} ({backend} {s['id']}); one session per folder")
    claude = os.environ.get("CC_SESSIONS_CLAUDE") or "claude"
    if not shutil.which(claude):
        raise SessionError(cc.EX_DEPS, f"missing dependency: {claude}")
    label = d.name or "claude"
    calls: list[str] = []
    res = {"backend": backend, "id": "", "name": label, "folder": str(d), "briefed": True, "message": "", "calls": calls}
    if backend == "tmux":
        argv = [tool("CC_SESSIONS_TMUX", "tmux") or "tmux", "new-window", "-d", "-c", str(d), "-n", label, "-P", "-F", "#{pane_id}", "--",
                claude, brief]
        calls.append(_show(argv[:-1]) + " <brief>")
        if not dry_run:
            r = _run(argv)
            if r.returncode != 0:
                raise SessionError(cc.EX_FAIL, f"tmux new-window failed: {r.stderr.strip() or r.returncode}")
            res["id"] = r.stdout.strip()
        res["message"] = f"opened a tmux window {res['id'] or '<new>'} in {d.name}"
        return res
    herdr = tool("CC_SESSIONS_HERDR", "herdr") or "herdr"
    name = agent_name(d, {s["name"] for s in info["sessions"]})
    res["name"] = name
    create = [herdr, "tab", "create", "--cwd", str(d), "--label", label, "--no-focus"]
    start = [herdr, "agent", "start", name, "--kind", "claude", "--pane"]
    wait = [herdr, "agent", "wait", name, "--until", "idle", "--timeout", "30000"]
    prompt = [herdr, "agent", "prompt", name, brief]
    if dry_run:
        calls += [_show(create), _show(start) + " <new pane>", _show(wait), _show(prompt[:-1]) + " <brief>"]
        res["message"] = f"would open a herdr tab in {d.name}"
        return res
    made = _run(create)
    try:
        pane = json.loads(made.stdout)["result"]["root_pane"]["pane_id"]
    except (ValueError, KeyError, TypeError):
        pane = ""
    if made.returncode != 0 or not pane:
        raise SessionError(cc.EX_FAIL, f"herdr could not open a tab: {(made.stderr or made.stdout).strip()[:200]}")
    res["id"] = pane
    for _ in range(5):  # a new tab's shell can take a moment to be ready
        s = _run([*start, pane])
        if s.returncode == 0 or "agent_pane_busy" not in (s.stdout + s.stderr):
            break
        time.sleep(2)
    if s.returncode != 0:
        raise SessionError(cc.EX_FAIL, f"herdr could not start Claude in {pane}: {(s.stderr or s.stdout).strip()[:200]}")
    if _run(wait, timeout=40).returncode != 0:
        # most likely Claude is at its folder-trust prompt: the brief would be typed into it, so it is not sent
        res["briefed"] = False
        res["message"] = f"opened a herdr tab {pane}, but Claude is not ready (a trust prompt?): answer it there; the brief was not sent"
        return res
    p = _run(prompt)
    if p.returncode != 0:
        raise SessionError(cc.EX_FAIL, f"opened {pane}, but the brief was not delivered: {(p.stderr or p.stdout).strip()[:200]}")
    res["message"] = f"opened a herdr tab {pane} in {d.name} and sent the brief"
    return res
