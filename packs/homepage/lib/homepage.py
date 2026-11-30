"""The homepage pack's half of the console: a richer Home and a live sessions page (docs/CONSOLE.md, "Homepage").

bin/console loads this file only when `homepage` is in packs.toml, and hands it its own helpers as `ui` (the
card, status and button builders the other pages use), so this file draws in the same design and the console's
safety model is untouched: it adds no action (its buttons are the console's own open.folder, open.editor and
session.open), no POST, and no source the Content-Security-Policy does not already allow.

What it reads, and nothing else:
  instance.toml [homepage]       zones, work_hours, browser_history
  git                            `git log -1` in each brain's folder
  gcal                           `gcal today --json`, only with the google pack on
  Chrome and Safari files        only with `browser_history = true`: Bookmarks, and a temp copy of History
  ~/.claude/sessions/<pid>.json  each live session's id and folder (the .key files beside them are never opened)
  ~/.claude/projects/...         each session's subagents (meta.json fields and file times) and, from the tail of
                                 its transcript, the `to` and `summary` of SendMessage calls. A message body is
                                 never read into a variable or shown: only those two fields are taken out.
  ccusage                        `daily` and `blocks --active`, `--json --offline`, kept 60 s
  tailscale                      `status --json`, only with the fleet pack on

Every block carries a status (ok, missing, stale, broken, or not checked) and names its source; a block that
could not be read says why and is never drawn as an empty pass. Slow reads (gcal, ccusage, tailscale) run on a
background thread, kept for a while, so a page never waits on them for long.

Test hooks (a path to a stand-in executable or directory; a path that does not exist switches the tool off):
CC_HOMEPAGE_GCAL, CC_HOMEPAGE_TAILSCALE, CC_HOMEPAGE_CLAUDE_DIR, CC_HOMEPAGE_CHROME_DIR, CC_HOMEPAGE_SAFARI_DIR,
CC_HOMEPAGE_TTL (seconds a slow read is kept; 0 reads every time). The console's CC_SESSIONS_* hooks apply too.
"""

from __future__ import annotations

import datetime as dt
import html
import json
import math
import os
import plistlib
import re
import shutil
import sqlite3
import subprocess
import tempfile
import threading
import time
import tomllib
from pathlib import Path
from urllib.parse import urlsplit
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

import cc
import cc_packs
import contracts
import sessions

HERE = Path(__file__).resolve().parent
DAY = (6, 18)  # local hours between which a place counts as day
WORK = (9, 18)  # the default working hours
TZ_NAME = re.compile(r"^[A-Za-z0-9_+./-]{1,64}$")
NOW_SHOWN = 3  # a brain's Now tasks listed on its card
SUB_FRESH = 180  # seconds since a subagent's file last changed that it still counts as running
SUB_FINISHED = 5  # finished subagents listed per session
TAIL = 400_000  # bytes read from the end of a transcript
MSG_WINDOW = 24 * 3600  # seconds a message stays on the page
MSG_MAX = 40
DASH = "–"


# ---------------------------------------------------------------- small things


def e(x) -> str:
    return html.escape("" if x is None else str(x), quote=True)


def read_text(name: str) -> str:
    return (HERE / name).read_text(encoding="utf-8").strip()


def css() -> str:
    return read_text("style.css")


def script() -> str:
    return read_text("home.js")


def run(argv: list[str], timeout: int) -> tuple[int, str, str]:
    """(exit code, stdout, stderr); 127 when the command cannot run, 124 when it took too long. Never raises."""
    try:
        r = subprocess.run(argv, capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL, check=False)
        return r.returncode, r.stdout, r.stderr
    except subprocess.TimeoutExpired:
        return 124, "", f"{Path(argv[0]).name} took longer than {timeout} s"
    except OSError as err:
        return 127, "", f"{Path(argv[0]).name} could not run ({type(err).__name__})"


def last_line(text: str, limit: int = 200) -> str:
    lines = [x.strip() for x in text.splitlines() if x.strip()]
    return lines[-1][:limit] if lines else ""


def tool(env: str, name: str, *extra: str) -> str | None:
    """The executable for `name`: the path in $env (None if it is not runnable), else the PATH's, else `extra`."""
    p = os.environ.get(env)
    if p is not None:
        return p if Path(p).is_file() and os.access(p, os.X_OK) else None
    hit = shutil.which(name)
    if hit:
        return hit
    return next((x for x in extra if Path(x).is_file() and os.access(x, os.X_OK)), None)


def enabled() -> list[str]:
    r = cc_packs.read_enabled()
    return r.data if r.ok else []


def ok(**kw) -> dict:
    return {"status": "ok", "reason": "", **kw}


def unchecked(reason: str, **kw) -> dict:
    return {"status": "not_checked", "reason": reason, **kw}


def broken(reason: str, **kw) -> dict:
    return {"status": "broken", "reason": reason, **kw}


def missing(reason: str, **kw) -> dict:
    return {"status": "missing", "reason": reason, **kw}


def ttl_override(default: float) -> float:
    """$CC_HOMEPAGE_TTL (seconds a slow read is kept; 0 reads every time) in place of `default`."""
    env = os.environ.get("CC_HOMEPAGE_TTL", "")
    return float(env) if re.fullmatch(r"\d+(\.\d+)?", env) else default


class Slot:
    """A slow read kept for `ttl` seconds (`fail` after a failure), refreshed on a background thread.

    get() waits for a refresh at most `wait` seconds; if it has not finished it returns the last answer, or
    "not checked: still being read" the first time, and the next page has the answer."""

    def __init__(self, fn, ttl: float = 60, fail: float = 20):
        self.fn, self.ttl, self.fail = fn, ttl, fail
        self.value: dict | None = None
        self.at = 0.0
        self.thread: threading.Thread | None = None
        self.lock = threading.Lock()

    def _refresh(self) -> None:
        try:
            v = self.fn()
        except Exception as err:  # noqa: BLE001 - a block must still draw
            v = broken(f"could not be read ({type(err).__name__})")
        with self.lock:
            self.value, self.at = v, time.monotonic()

    def get(self, wait: float = 8.0) -> dict:
        with self.lock:
            limit = ttl_override(self.ttl if self.value and self.value["status"] == "ok" else self.fail)
            if self.value is not None and time.monotonic() - self.at < limit:
                return self.value
            th = self.thread
            if th is None or not th.is_alive():
                th = self.thread = threading.Thread(target=self._refresh, daemon=True)
                th.start()
        th.join(wait)
        with self.lock:
            return self.value or unchecked("still being read; reload in a moment")


def source(ui, text: str) -> str:
    return f'<p class="note">Source: {e(text)}</p>'


def unavailable(ui, what: str, v: dict) -> str:
    """A block whose data is not there: its status and why, never an empty list."""
    st = v["status"]
    label = {"not_checked": "not checked", "missing": "missing", "broken": "broken", "stale": "stale"}.get(st, st)
    dot = "missing" if st in ("not_checked", "missing") else st
    return f'<p class="problem">{ui.status(dot, label)} {e(what)}: {e(v["reason"])}</p>'


# ---------------------------------------------------------------- config: instance.toml [homepage]


def read_config() -> contracts.Read:
    """{zones: [{label, tz}], work_hours: (start, end), browser_history: bool}. A bad entry is left out and named."""
    data = {"zones": [], "work_hours": WORK, "browser_history": False}
    p = cc.home_path("instance.toml")
    if not p.is_file():
        return contracts.Read(contracts.OK, data)
    try:
        doc = tomllib.loads(p.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, tomllib.TOMLDecodeError) as err:
        return contracts.Read(contracts.BROKEN, data, f"instance.toml: {err}")
    sec = doc.get("homepage", {})
    if not isinstance(sec, dict):
        return contracts.Read(contracts.BROKEN, data, "instance.toml: [homepage] must be a table")
    problems: list[str] = []
    for i, z in enumerate(sec.get("zones", []) if isinstance(sec.get("zones", []), list) else [None], 1):
        label, tz = (z.get("label"), z.get("tz")) if isinstance(z, dict) else (None, None)
        if not isinstance(label, str) or not label.strip() or len(label) > 40 or not isinstance(tz, str) or not TZ_NAME.match(tz):
            problems.append(f"zone #{i}: a label (up to 40 characters) and a tz such as Europe/London")
            continue
        try:
            ZoneInfo(tz)
        except (ZoneInfoNotFoundError, ValueError, OSError):
            problems.append(f"zone {label!r}: no time zone named {tz!r} on this Mac")
            continue
        data["zones"].append({"label": label.strip(), "tz": tz})
    wh = sec.get("work_hours", list(WORK))
    if isinstance(wh, list) and len(wh) == 2 and all(isinstance(x, int) and not isinstance(x, bool) and 0 <= x <= 24 for x in wh) and wh[0] < wh[1]:
        data["work_hours"] = (wh[0], wh[1])
    else:
        problems.append("work_hours: two whole hours, such as [9, 18]")
    bh = sec.get("browser_history", False)
    if isinstance(bh, bool):
        data["browser_history"] = bh
    else:
        problems.append("browser_history: true or false")
    return contracts.Read(contracts.BROKEN if problems else contracts.OK, data, "; ".join(problems))


# ---------------------------------------------------------------- clocks


def offset_text(minutes: int) -> str:
    sign = "+" if minutes >= 0 else "-"
    h, m = divmod(abs(minutes), 60)
    return "UTC" + (f"{sign}{h}" + (f":{m:02d}" if m else "") if minutes else "")


def zone_view(z: dict, t: dt.datetime, work: tuple[int, int]) -> dict:
    zi = ZoneInfo(z["tz"])
    here = t.astimezone()
    there = t.astimezone(zi)
    off = int((there.utcoffset() or dt.timedelta()).total_seconds() // 60)
    mine = int((here.utcoffset() or dt.timedelta()).total_seconds() // 60)
    hour = there.hour + there.minute / 60
    return {"label": z["label"], "tz": z["tz"], "time": there.strftime("%H:%M"), "offset": offset_text(off), "diff_min": off - mine,
            "day": DAY[0] <= hour < DAY[1], "working": work[0] <= hour < work[1] and there.weekday() < 5}


def diff_text(minutes: int) -> str:
    if minutes == 0:
        return "same time as this Mac"
    h = abs(minutes) / 60
    num = f"{int(h)}" if h == int(h) else f"{h:g}"
    return f"{num} h {'ahead of' if minutes > 0 else 'behind'} this Mac"


def clock_card(ui, cfg: contracts.Read, t: dt.datetime) -> str:
    here = t.astimezone()
    work = cfg.data["work_hours"]
    big = (f'<p class="hp-clock" data-hp-clock aria-live="off">{e(here.strftime("%H:%M"))}</p>'
           f'<p class="row-sub"><span data-hp-date>{e(here.strftime("%A, %-d %B %Y"))}</span> · '
           f'<span data-hp-zone>{e(here.tzname() or "this Mac")}</span> <span class="meta">(this Mac; the browser\'s time zone replaces it when the page runs)</span></p>')
    rows = ""
    for z in cfg.data["zones"]:
        v = zone_view(z, t, work)
        rows += (f'<li class="hp-zone" data-hp-tz="{e(v["tz"])}" data-hp-ws="{work[0]}" data-hp-we="{work[1]}">'
                 f'<span class="hp-z-label">{e(v["label"])}</span><span class="hp-z-time">{e(v["time"])}</span>'
                 f'<span class="hp-z-off meta">{e(v["offset"])}</span>'
                 f'<span class="hp-chips"><span class="hp-chip" data-kind="day">{"day" if v["day"] else "night"}</span>'
                 f'<span class="hp-chip" data-kind="work" data-on="{"true" if v["working"] else "false"}">'
                 f'{"working hours" if v["working"] else "outside working hours"}</span></span></li>')
    inner = big
    if rows:
        inner += f'<ul class="hp-zones">{rows}</ul><p class="note">Working hours {work[0]:02d}:00{DASH}{work[1]:02d}:00 on weekdays.</p>'
    else:
        inner += ('<p class="note">No other time zones. Add <span class="mono">[homepage] zones = [{label = "London", tz = "Europe/London"}]</span> '
                  "to instance.toml.</p>")
    if cfg.status != contracts.OK:
        inner += unavailable(ui, "instance.toml [homepage]", broken(cfg.reason))
    return ui.card("Time", inner + source(ui, "this Mac's clock and the time zone database; instance.toml [homepage]"))


def search_card(ui) -> str:
    box = ('<div data-needs-js hidden><input class="field hp-search" type="search" data-hp-search aria-label="Search brains, links and dashboards" '
           'placeholder="Search brains, links and dashboards" autocomplete="off"><p class="note" data-hp-count></p></div>')
    return ui.card("Search", box + '<p class="note hp-nojs">Search needs the page script. It filters what is on this page and sends nothing anywhere.</p>')


# ---------------------------------------------------------------- brains


_GIT: dict[str, tuple[float, dict]] = {}


def git_facts(folder: Path) -> dict:
    key = str(folder)
    hit = _GIT.get(key)
    if hit and time.monotonic() - hit[0] < ttl_override(60):
        return hit[1]
    git = shutil.which("git")
    if not git:
        v = unchecked("git is not installed")
    else:
        rc, out, err = run([git, "-C", str(folder), "log", "-1", "--format=%h%x1f%cI%x1f%s"], 5)
        parts = out.rstrip("\n").split("\x1f")
        if rc == 0 and len(parts) == 3:
            v = ok(hash=parts[0], at=parts[1], subject=parts[2][:140])
        elif "not a git repository" in err:
            v = missing("not a git repository")
        elif "does not have any commits" in err:
            v = missing("no commits yet")
        else:
            v = broken(last_line(err) or f"git stopped with exit {rc}")
    _GIT[key] = (time.monotonic(), v)
    return v


def monogram(name: str) -> str:
    words = [w for w in re.split(r"[-_. ]+", name) if w]
    if len(words) >= 2:
        return (words[0][0] + words[1][0]).upper()
    return (name[:2] or "?").upper()


def overdue(items: list[dict], today: str) -> int:
    return sum(1 for i in items if i.get("due") and i["due"] < today and not i["done"])


def brains_card(ui, c: dict, t: dt.datetime) -> str:
    today = t.astimezone().date().isoformat()
    cards = ""
    dirs = {x["name"]: x["dir"] for x in ui.registry()[0]}
    for b in c["brains"]:
        name, tv, d = b["name"], b["tasks"], b["dashboard"]
        folder = dirs.get(name, "")
        if b["folder"] and folder:
            g = git_facts(Path(folder))
            if g["status"] == "ok":
                commit = (f'<span class="mono">{e(g["hash"])}</span> {e(g["subject"])} {ui.when(g["at"], t, "meta")}')
            else:
                commit = ui.status("missing" if g["status"] in ("not_checked", "missing") else g["status"],
                                   "not checked" if g["status"] == "not_checked" else g["status"]) + f' {e(g["reason"])}'
        else:
            commit = ui.status("missing", "not checked") + " the folder is not there"
        if tv.get("sections"):
            now_ = tv["now"]
            late = overdue(now_, today)
            count = ui.count_word(len(now_), "task") + " in Now"
            if late:
                count += f' {ui.status("fail", f"{late} overdue")}'
            first = "".join(f'<li title="{e(i["text"])}">{e(i["text"])}' + (f' <span class="meta">due {e(i["due"])}</span>' if i["due"] else "") + "</li>" for i in now_[:NOW_SHOWN])
            more = f'<li class="meta">and {len(now_) - NOW_SHOWN} more</li>' if len(now_) > NOW_SHOWN else ""
            tasks = f'<p class="row-sub"><span class="label">Now</span> {count}</p>' + (f'<ul class="hp-now">{first}{more}</ul>' if now_ else "")
        else:
            tasks = f'<p class="row-sub"><span class="label">Now</span> {ui.status("missing", "not checked")} TASKS.md: {e(tv["reason"] or tv["status"])}</p>'
        words = [name, b["kind"], b["note"] or "", d.get("title", ""), d.get("goal", "")] + [i["text"] for i in tv.get("now", [])]
        text = " ".join(str(w) for w in words).lower()
        buttons = ""
        if b["folder"]:
            brief = ui.brief_for(name, "start a session here: read CLAUDE.md and TASKS.md, then tell me what is next and wait.")
            buttons = ui.acts(ui.btn("Folder", "open.folder", {"brain": name}) + ui.btn("Editor", "open.editor", {"brain": name})
                              + ui.btn("Claude", "session.open", {"brain": name, "brief": brief}))
        cards += (f'<article class="hp-brain" data-hp-item data-hp-text="{e(text)}">'
                  f'<div class="hp-brain-head"><span class="hp-mono" aria-hidden="true">{e(monogram(name))}</span>'
                  f'<div><h3 class="brain-name"><a href="/tasks/{ui.brain_href(name)}">{e(name)}</a></h3>'
                  f'<p class="meta">{e(b["note"] or b["kind"])}</p></div></div>'
                  f'<p class="row-sub"><span class="label">Last commit</span> {commit}</p>{tasks}{ui.dashboard_line(name, d, t)}{buttons}</article>')
    inner = f'<div class="hp-grid">{cards}</div>'
    if c["registry"]["status"] != contracts.OK:
        inner = ui.problem("brains.toml", c["registry"]["status"], c["registry"]["reason"]) + inner
    inner += source(ui, "brains.toml, each brain's TASKS.md, .dashboard/state.json, and git log in its folder")
    return ui.card("Brains", inner, f'<span class="count">{ui.count_word(len(c["brains"]), "brain")}</span>')


def links_card(ui, c: dict) -> str:
    ls = c["links"]
    inner = ""
    if ls["status"] in (contracts.MISSING, contracts.BROKEN):
        inner += ui.problem("instance.toml", ls["status"], ls["reason"])
    if ls["items"]:
        inner += '<ul class="rows">' + "".join(
            f'<li class="row" data-hp-item data-hp-text="{e((i["name"] + " " + i["url"]).lower())}">'
            f'<a class="dash-link row-main" href="{e(i["url"])}" rel="noopener noreferrer">{e(i["name"])}</a>'
            f'<span class="row-time">{e(urlsplit(i["url"]).hostname)}</span></li>' for i in ls["items"]) + "</ul>"
    elif ls["status"] == contracts.OK:
        inner += '<p class="empty">No links yet. Add <span class="mono">[[console.link]]</span> tables to instance.toml; docs/CONSOLE.md shows how.</p>'
    return ui.card("Links", inner + source(ui, "instance.toml [[console.link]]"))


# ---------------------------------------------------------------- calendar (google pack)


def read_calendar() -> dict:
    exe = tool("CC_HOMEPAGE_GCAL", "gcal", str(cc.product_path("packs", "google", "bin", "gcal")))
    if not exe:
        return unchecked("gcal is not installed")
    rc, out, err = run([exe, "today", "--json"], 25)
    if rc != 0:
        why = last_line(err) or last_line(out) or f"exit {rc}"
        if rc in (3, 4, 5):
            return unchecked(f"gcal is not set up ({why})")
        return broken(f"gcal today stopped with exit {rc}: {why}")
    try:
        rows = json.loads(out)
        if not isinstance(rows, list):
            raise ValueError("not a list")
    except ValueError:
        return broken("gcal today answered in a way this page does not know")
    events = []
    for r in rows:
        if not isinstance(r, dict):
            continue
        s, en = r.get("start") if isinstance(r.get("start"), dict) else {}, r.get("end") if isinstance(r.get("end"), dict) else {}
        events.append({"title": str(r.get("summary") or "(no title)")[:200], "start": s.get("dateTime") or s.get("date") or "",
                       "end": en.get("dateTime") or en.get("date") or "", "all_day": "date" in s and "dateTime" not in s,
                       "where": str(r.get("location") or "")[:200], "calendar": str(r.get("_calendar") or "")[:80]})
    return ok(events=events, at=dt.datetime.now(dt.timezone.utc).isoformat())


_CAL = Slot(read_calendar, ttl=300, fail=60)


def calendar_card(ui, t: dt.datetime) -> str:
    v = _CAL.get()
    if v["status"] != "ok":
        inner = unavailable(ui, "today's events", v)
    else:
        rows = ""
        for ev in v["events"]:
            if ev["all_day"]:
                when_ = "all day"
            else:
                s, en = ui.parse_iso(ev["start"]), ui.parse_iso(ev["end"])
                when_ = (s.astimezone().strftime("%H:%M") + (DASH + en.astimezone().strftime("%H:%M") if en else "")) if s else ev["start"]
            sub = " · ".join(x for x in (ev["where"], ev["calendar"]) if x)
            rows += (f'<li class="row"><span class="row-main">{e(ev["title"])}</span><span class="row-time">{e(when_)}</span>'
                     + (f'<span class="row-sub">{e(sub)}</span>' if sub else "") + "</li>")
        inner = f'<ul class="rows">{rows}</ul>' if rows else '<p class="empty">No events today in the calendars gcal reads.</p>'
    return ui.card("Calendar", inner + source(ui, "gcal today --json (the google pack)"),
                   f'<span class="count">{len(v["events"])}</span>' if v["status"] == "ok" else "")


# ---------------------------------------------------------------- bookmarks and most-visited (off by default)

HIST_TOP = 12
MARKS_MAX = 80
_BROWSER = Slot(lambda: read_browser(), ttl=300, fail=60)


def chrome_root() -> Path:
    env = os.environ.get("CC_HOMEPAGE_CHROME_DIR")
    if env is not None:
        return Path(env)
    home = Path.home()
    return home / "Library" / "Application Support" / "Google" / "Chrome" if os.uname().sysname == "Darwin" else home / ".config" / "google-chrome"


def safari_root() -> Path:
    env = os.environ.get("CC_HOMEPAGE_SAFARI_DIR")
    return Path(env) if env is not None else Path.home() / "Library" / "Safari"


def web_url(url) -> bool:
    if not isinstance(url, str) or not url or len(url) > 2000 or re.search(r"[\s\x00-\x1f\x7f]", url):
        return False
    try:
        u = urlsplit(url)
        return u.scheme in ("http", "https") and bool(u.hostname)
    except ValueError:
        return False


def walk_chrome(node, folder: str, out: list[dict]) -> None:
    if not isinstance(node, dict):
        return
    if node.get("type") == "url" and web_url(node.get("url")):
        out.append({"title": str(node.get("name") or node["url"])[:200], "url": node["url"], "folder": folder})
    for child in node.get("children", []) if isinstance(node.get("children"), list) else []:
        walk_chrome(child, str(node.get("name") or folder)[:80] if node.get("type") == "folder" else folder, out)


def hosts_from(rows: list[tuple[str, int]]) -> list[dict]:
    acc: dict[str, int] = {}
    for url, n in rows:
        if web_url(url):
            h = (urlsplit(url).hostname or "").removeprefix("www.")
            acc[h] = acc.get(h, 0) + max(int(n or 0), 0)
    top = sorted(acc.items(), key=lambda kv: (-kv[1], kv[0]))[:HIST_TOP]
    return [{"host": h, "visits": n, "url": f"https://{h}/"} for h, n in top]


def read_sqlite_copy(path: Path, query: str) -> list[tuple]:
    """Rows from a temporary copy of a browser's database, opened read-only; the copy is deleted at once."""
    d = tempfile.mkdtemp(prefix="cc-homepage-")
    try:
        os.chmod(d, 0o700)
        copy = Path(d) / "db"
        shutil.copyfile(path, copy)
        con = sqlite3.connect(f"file:{copy}?mode=ro", uri=True, timeout=2)
        try:
            return con.execute(query).fetchall()
        finally:
            con.close()
    finally:
        shutil.rmtree(d, ignore_errors=True)


def read_chrome() -> dict:
    root = chrome_root()
    if not root.is_dir():
        return missing(f"Chrome's folder was not found ({root.name})")
    marks: list[dict] = []
    visits: list[tuple[str, int]] = []
    seen = notes = 0
    for prof in sorted(p for p in root.iterdir() if p.is_dir() and (p.name == "Default" or p.name.startswith("Profile "))):
        b, h = prof / "Bookmarks", prof / "History"
        if b.is_file():
            try:
                doc = json.loads(b.read_text(encoding="utf-8"))
                for key in ("bookmark_bar", "other", "synced"):
                    walk_chrome((doc.get("roots") or {}).get(key), "", marks)
                seen += 1
            except (OSError, ValueError, UnicodeDecodeError, AttributeError):
                notes += 1
        if h.is_file():
            try:
                visits += [(str(r[0]), int(r[1] or 0)) for r in read_sqlite_copy(h, "SELECT url, visit_count FROM urls ORDER BY visit_count DESC LIMIT 3000")]
                seen += 1
            except (OSError, sqlite3.Error):
                notes += 1
    if not seen:
        return broken("no Bookmarks or History file could be read in Chrome's profiles")
    return ok(bookmarks=marks[:MARKS_MAX], bookmarks_total=len(marks), sites=hosts_from(visits), unreadable=notes)


def read_safari() -> dict:
    root = safari_root()
    reason = ("macOS keeps Safari's files behind Full Disk Access for the app that runs the console, and the console never asks for it; "
              "Chrome's are read instead")
    marks: list[dict] = []
    visits: list[tuple[str, int]] = []
    if not root.is_dir():
        return missing("Safari's folder was not found")
    got = 0
    try:
        with open(root / "Bookmarks.plist", "rb") as f:
            doc = plistlib.load(f)

        def walk(n, folder=""):
            if not isinstance(n, dict):
                return
            if n.get("WebBookmarkType") == "WebBookmarkTypeLeaf":
                url = n.get("URLString")
                title = (n.get("URIDictionary") or {}).get("title") or url
                if web_url(url):
                    marks.append({"title": str(title)[:200], "url": url, "folder": folder})
            for ch in n.get("Children", []) if isinstance(n.get("Children"), list) else []:
                walk(ch, str(n.get("Title") or folder)[:80])

        walk(doc)
        got += 1
    except PermissionError:
        return unchecked(f"not readable: {reason}")
    except (OSError, plistlib.InvalidFileException, ValueError):
        pass
    try:
        visits = [(str(r[0]), int(r[1] or 0)) for r in read_sqlite_copy(root / "History.db", "SELECT url, visit_count FROM history_items ORDER BY visit_count DESC LIMIT 3000")]
        got += 1
    except PermissionError:
        return unchecked(f"not readable: {reason}")
    except (OSError, sqlite3.Error):
        pass
    if not got:
        return unchecked(f"not readable: {reason}")
    return ok(bookmarks=marks[:MARKS_MAX], bookmarks_total=len(marks), sites=hosts_from(visits), unreadable=0)


def read_browser() -> dict:
    return ok(chrome=read_chrome(), safari=read_safari())


def browser_cards(ui, cfg: contracts.Read) -> str:
    if not cfg.data["browser_history"]:
        return ""
    both = _BROWSER.get()
    if both["status"] != "ok":
        return ui.card("Bookmarks and most-visited sites", unavailable(ui, "the browsers", both))
    out = ""
    for key, label in (("chrome", "Chrome"), ("safari", "Safari")):
        v = both[key]
        if v["status"] != "ok":
            inner = unavailable(ui, f"{label}'s bookmarks and history", v)
        else:
            sites = "".join(
                f'<li class="row" data-hp-item data-hp-text="{e(s["host"])}"><a class="dash-link row-main" href="{e(s["url"])}" rel="noopener noreferrer">{e(s["host"])}</a>'
                f'<span class="row-time">{s["visits"]} visits</span></li>' for s in v["sites"])
            marks = "".join(
                f'<li class="row" data-hp-item data-hp-text="{e((m["title"] + " " + m["url"]).lower())}"><a class="dash-link row-main" href="{e(m["url"])}" rel="noopener noreferrer">{e(m["title"])}</a>'
                f'<span class="row-time">{e(m["folder"] or urlsplit(m["url"]).hostname)}</span></li>' for m in v["bookmarks"])
            inner = ('<h3 class="group-head">Most visited</h3>' + (f'<ul class="rows">{sites}</ul>' if sites else '<p class="empty">No visits were found.</p>')
                     + f'<details><summary>Bookmarks <span class="meta">{v["bookmarks_total"]} found'
                     + (f", the first {MARKS_MAX} shown" if v["bookmarks_total"] > MARKS_MAX else "") + "</span></summary>"
                     + (f'<ul class="rows">{marks}</ul>' if marks else '<p class="empty">No bookmarks were found.</p>') + "</details>")
            if v.get("unreadable"):
                inner += unavailable(ui, f"{label}'s files", broken(f"{v['unreadable']} file(s) could not be read"))
        out += ui.card(f"{label}: bookmarks and most-visited sites", inner + source(ui, f"{label}'s own files on this Mac, copied to a temp file, read-only; shown only here, sent nowhere"))
    return out


# ---------------------------------------------------------------- devices (fleet pack)


def read_tailscale() -> dict:
    exe = tool("CC_HOMEPAGE_TAILSCALE", "tailscale", "/Applications/Tailscale.app/Contents/MacOS/Tailscale")
    if not exe:
        return unchecked("tailscale is not installed")
    rc, out, err = run([exe, "status", "--json"], 6)
    if rc != 0:
        return unchecked(f"tailscale did not answer ({last_line(err) or 'exit ' + str(rc)})")
    try:
        doc = json.loads(out)
        if not isinstance(doc, dict):
            raise ValueError("not an object")
    except ValueError:
        return broken("tailscale status answered in a way this page does not know")
    state = str(doc.get("BackendState") or "")
    if state and state != "Running":
        return unchecked(f"tailscale is {state}")
    rows = []
    peers = doc.get("Peer") if isinstance(doc.get("Peer"), dict) else {}
    for me, p in ([(True, doc.get("Self"))] if isinstance(doc.get("Self"), dict) else []) + [(False, p) for p in peers.values()]:
        if not isinstance(p, dict):
            continue
        online = bool(p.get("Online")) or me
        relay = str(p.get("Relay") or "")
        link = "offline" if not online else "this Mac" if me else "direct" if p.get("CurAddr") else f"relay {relay}".strip() if (relay or p.get("Active")) else "online"
        seen = None if online else str(p.get("LastSeen") or "")
        rows.append({"host": str(p.get("HostName") or p.get("DNSName") or "?")[:80], "os": str(p.get("OS") or "")[:30], "online": online,
                     "link": link, "last_seen": seen if seen and not seen.startswith("0001") else None, "self": me})
    rows.sort(key=lambda r: (not r["self"], not r["online"], r["host"].lower()))
    return ok(devices=rows)


_TAIL = Slot(read_tailscale, ttl=30, fail=30)


def devices_card(ui, t: dt.datetime) -> str:
    v = _TAIL.get(wait=5)
    if v["status"] != "ok":
        inner = unavailable(ui, "devices", v)
    else:
        rows = ""
        for d in v["devices"]:
            st = "ok" if d["online"] else "missing"
            sub = " · ".join(x for x in (d["os"], d["link"]) if x)
            right = ui.status(st, "online" if d["online"] else "offline") + (f' {ui.when(d["last_seen"], t, "meta")}' if d["last_seen"] else "")
            rows += f'<li class="row"><span class="row-main">{e(d["host"])}</span><span class="row-time">{right}</span><span class="row-sub">{e(sub)}</span></li>'
        inner = f'<ul class="rows">{rows}</ul>' if rows else '<p class="empty">Tailscale lists no devices.</p>'
    return ui.card("Devices", inner + source(ui, "tailscale status --json (the fleet pack)"), f'<span class="count">{len(v["devices"])}</span>' if v["status"] == "ok" else "")


# ---------------------------------------------------------------- usage (ccusage)


def read_usage() -> dict:
    exe = sessions.tool("CC_SESSIONS_CCUSAGE", "ccusage")
    if not exe:
        return unchecked("ccusage is not installed")
    today = dt.datetime.now().astimezone().date().isoformat()
    env = os.environ.get("CC_CONSOLE_NOW")
    if env:
        parsed = None
        try:
            parsed = dt.datetime.fromisoformat(env)
        except ValueError:
            pass
        if parsed:
            today = (parsed if parsed.tzinfo else parsed.replace(tzinfo=dt.timezone.utc)).astimezone().date().isoformat()
    rc, out, err = run([exe, "daily", "--json", "--offline"], 30)
    try:
        if rc != 0:
            raise ValueError(last_line(err) or f"exit {rc}")
        rows = json.loads(out)["daily"]
        if not isinstance(rows, list):
            raise ValueError("no daily rows")
        row = next((x for x in rows if isinstance(x, dict) and today in (x.get("period"), x.get("date"))), None)
        cost = float((row or {}).get("totalCost", (row or {}).get("cost", 0)) or 0)
        tokens = int((row or {}).get("totalTokens", 0) or 0)
    except (ValueError, KeyError, TypeError) as err2:
        return unchecked(f"ccusage did not give a usable answer ({err2})")
    block: dict = unchecked("no answer")
    rc, out, err = run([exe, "blocks", "--active", "--json", "--offline"], 30)
    try:
        if rc != 0:
            raise ValueError(last_line(err) or f"exit {rc}")
        bl = [b for b in json.loads(out)["blocks"] if isinstance(b, dict) and not b.get("isGap") and b.get("isActive") is not False]
        if not bl:
            block = ok(active=False)
        else:
            b = bl[0]
            proj = b.get("projection") if isinstance(b.get("projection"), dict) else {}
            burn = b.get("burnRate") if isinstance(b.get("burnRate"), dict) else {}
            num = lambda v: float(v) if isinstance(v, (int, float)) and not isinstance(v, bool) else None  # noqa: E731
            block = ok(active=True, start=b.get("startTime"), end=b.get("endTime"), cost=num(b.get("costUSD")), tokens=int(num(b.get("totalTokens")) or 0),
                       per_hour=num(burn.get("costPerHour")), minutes_left=num(proj.get("remainingMinutes")), projected=num(proj.get("totalCost")))
    except (ValueError, KeyError, TypeError) as err2:
        block = unchecked(f"ccusage blocks did not give a usable answer ({err2})")
    return ok(today=today, cost=cost, tokens=tokens, block=block)


_USAGE = Slot(read_usage, ttl=60, fail=60)


def tokens_text(n: int) -> str:
    return f"{n / 1e9:.1f} B" if n >= 1e9 else f"{n / 1e6:.1f} M" if n >= 1e6 else f"{n / 1e3:.0f} k" if n >= 1e3 else str(n)


def usage_card(ui, v: dict) -> str:
    if v["status"] != "ok":
        inner = f'<p class="problem">{ui.status("missing", "not checked")} usage unavailable: {e(v["reason"])}</p>'
    else:
        inner = (f'<p class="row-sub"><span class="label">Today ({e(v["today"])})</span> ${v["cost"]:.2f} · {tokens_text(v["tokens"])} tokens '
                 '<span class="meta">API-equivalent price of what was used, not a bill</span></p>')
        b = v["block"]
        if b["status"] != "ok":
            inner += f'<p class="row-sub"><span class="label">5-hour block</span> {ui.status("missing", "not checked")} unavailable: {e(b["reason"])}</p>'
        elif not b["active"]:
            inner += '<p class="row-sub"><span class="label">5-hour block</span> none is active right now</p>'
        else:
            bits = [f"${b['cost']:.2f}" if b["cost"] is not None else "", f"{tokens_text(b['tokens'])} tokens",
                    f"${b['per_hour']:.2f} an hour" if b["per_hour"] is not None else "",
                    f"{int(b['minutes_left'])} min left" if b["minutes_left"] is not None else ""]
            inner += f'<p class="row-sub"><span class="label">5-hour block</span> {e(" · ".join(x for x in bits if x))}</p>'
    return ui.card("Usage", inner + source(ui, "ccusage daily and blocks --active, --json --offline, kept 60 s"))


# ---------------------------------------------------------------- live sessions


def claude_dir() -> Path:
    return Path(os.environ.get("CC_HOMEPAGE_CLAUDE_DIR") or Path.home() / ".claude")


def registry_entries() -> list[dict]:
    """Live sessions' ids and folders from <claude dir>/sessions/<pid>.json. Only those files are opened."""
    out = []
    d = claude_dir() / "sessions"
    try:
        names = sorted(os.listdir(d))
    except OSError:
        return out
    for fn in names:
        if not re.fullmatch(r"\d+\.json", fn):
            continue
        try:
            j = json.loads((d / fn).read_text(encoding="utf-8"))
        except (OSError, ValueError, UnicodeDecodeError):
            continue
        if isinstance(j, dict) and isinstance(j.get("sessionId"), str) and re.fullmatch(r"[0-9A-Za-z-]{8,64}", j["sessionId"]) and isinstance(j.get("cwd"), str):
            out.append({"id": j["sessionId"], "cwd": j["cwd"], "updated": j.get("updatedAt") if isinstance(j.get("updatedAt"), (int, float)) else 0})
    return out


def project_dir(cwd: str) -> Path:
    return claude_dir() / "projects" / re.sub(r"[^A-Za-z0-9]", "-", cwd)


def parse_ts(v) -> dt.datetime | None:
    if not isinstance(v, str):
        return None
    try:
        d = dt.datetime.fromisoformat(v.replace("Z", "+00:00"))
    except ValueError:
        return None
    return d if d.tzinfo else d.replace(tzinfo=dt.timezone.utc)


def clean(text: str, limit: int) -> str:
    return re.sub(r"[\x00-\x1f\x7f]+", " ", text).strip()[:limit]


def scan_subagents(pdir: Path, session_id: str, t: dt.datetime) -> dict:
    """The subagents of one session from <project dir>/<sessionId>/subagents/: the fields of each meta.json and the
    file times, nothing from the transcripts."""
    out = {"running": 0, "finished_today": 0, "items": []}
    d = pdir / session_id / "subagents"
    try:
        entries = list(os.scandir(d))
    except OSError:
        return out
    midnight = t.astimezone().replace(hour=0, minute=0, second=0, microsecond=0)
    items = []
    for ent in entries:
        n = ent.name
        if not (n.startswith("agent-") and n.endswith(".meta.json")):
            continue
        aid = n[len("agent-"):-len(".meta.json")]
        try:
            last = dt.datetime.fromtimestamp(os.stat(os.path.join(d, f"agent-{aid}.jsonl")).st_mtime, dt.timezone.utc)
            meta = json.loads(Path(ent.path).read_text(encoding="utf-8"))
        except (OSError, ValueError, UnicodeDecodeError):
            continue
        if not isinstance(meta, dict):
            continue
        running = not meta.get("finished") and (t - last).total_seconds() < SUB_FRESH
        if not running and last < midnight:
            continue
        items.append({"id": aid[:24], "type": clean(str(meta.get("agentType") or "agent"), 40), "description": clean(str(meta.get("description") or ""), 100),
                      "model": clean(str(meta.get("model") or ""), 40), "running": running, "last": last.isoformat()})
    items.sort(key=lambda x: x["last"], reverse=True)
    run_ = [x for x in items if x["running"]]
    fin = [x for x in items if not x["running"]]
    out.update(running=len(run_), finished_today=len(fin), items=run_ + fin[:SUB_FINISHED])
    return out


_SENDS: dict[str, tuple[int, int, list]] = {}


def scan_sends(path: Path) -> list[tuple[dt.datetime, str, str]]:
    """(time, to, summary) of each SendMessage in the tail of a transcript. Only a line that names SendMessage is
    parsed, and only `to` and `summary` leave the loop: the message itself is never kept or shown."""
    try:
        st = path.stat()
    except OSError:
        return []
    hit = _SENDS.get(str(path))
    if hit and hit[0] == st.st_size and hit[1] == st.st_mtime_ns:
        return hit[2]
    sends: list[tuple[dt.datetime, str, str]] = []
    try:
        with open(path, "rb") as f:
            start = max(0, st.st_size - TAIL)
            f.seek(start)
            lines = f.read().split(b"\n")
    except OSError:
        return []
    if start > 0:
        lines = lines[1:]  # the first line is cut
    for raw in lines:
        if b'"SendMessage"' not in raw:
            continue
        try:
            j = json.loads(raw)
        except ValueError:
            continue
        ts = parse_ts(j.get("timestamp")) if isinstance(j, dict) else None
        content = (j.get("message") or {}).get("content") if isinstance(j, dict) and isinstance(j.get("message"), dict) else None
        if not ts or not isinstance(content, list):
            continue
        for item in content:
            if isinstance(item, dict) and item.get("type") == "tool_use" and item.get("name") == "SendMessage" and isinstance(item.get("input"), dict):
                to, summary = item["input"].get("to"), item["input"].get("summary")
                if isinstance(to, str):
                    sends.append((ts, clean(to, 80), clean(summary, 120) if isinstance(summary, str) else ""))
        del j, content
    _SENDS[str(path)] = (st.st_size, st.st_mtime_ns, sends)
    return sends


_SUBAGENT_ID = re.compile(r"^(a[0-9a-f]{12,}|main)$")


def resolve(to: str, items: list[dict]) -> dict | None:
    key = to.strip().lower()
    for s in items:
        if key in (s["name"].lower(), s["id"].lower()):
            return s
    for s in items:
        if key and key in (s["brain"].lower(), Path(s["folder"]).name.lower()):
            return s
    return None


def herdr_spaces() -> dict[str, str]:
    """{workspace id: its label} from `herdr workspace list`; empty when herdr does not answer."""
    herdr = sessions.tool("CC_SESSIONS_HERDR", "herdr")
    if not herdr:
        return {}
    rc, out, _ = run([herdr, "workspace", "list"], 8)
    try:
        rows = json.loads(out)["result"]["workspaces"] if rc == 0 else []
        return {str(w["workspace_id"]): clean(str(w.get("label") or ""), 40) for w in rows if isinstance(w, dict) and "workspace_id" in w}
    except (ValueError, KeyError, TypeError):
        return {}


def live_state(ui, t: dt.datetime) -> dict:
    """Everything /live draws, and /live.json prints. No message body is in it."""
    brains = ui.registry()[0]
    info = sessions.list_sessions(brains)
    spaces = herdr_spaces() if info["backend"] == "herdr" else {}
    reg = registry_entries()
    items: list[dict] = []
    sends: list[tuple[dict, dt.datetime, str, str]] = []
    for s in info["sessions"]:
        folder = s["folder"]
        entry = None
        if folder:
            here = Path(folder).resolve()
            mine = [r for r in reg if Path(r["cwd"]).resolve() == here]
            entry = max(mine, key=lambda r: r["updated"]) if mine else None
        cluster = spaces.get(s.get("workspace", "")) or s["brain"] or "Other folders"
        subs = {"running": 0, "finished_today": 0, "items": []}
        item = {"id": s["id"], "name": s["name"], "folder": folder, "brain": s["brain"], "state": s["state"], "cluster": cluster,
                "subagents": subs, "tracked": entry is not None}
        if entry:
            pdir = project_dir(entry["cwd"])
            item["subagents"] = scan_subagents(pdir, entry["id"], t)
            for ts, to, summary in scan_sends(pdir / f"{entry['id']}.jsonl"):
                if (t - ts).total_seconds() <= MSG_WINDOW and not _SUBAGENT_ID.match(to.strip()):
                    sends.append((item, ts, to, summary))
        items.append(item)
    msgs = []
    for src, ts, to, summary in sorted(sends, key=lambda x: x[1], reverse=True)[:MSG_MAX]:
        dst = resolve(to, items)
        msgs.append({"from": src["id"], "from_name": src["name"], "to": dst["id"] if dst else "", "to_name": dst["name"] if dst else to,
                     "summary": summary, "at": ts.isoformat()})
    order: list[str] = []
    for s in sorted(items, key=lambda x: (x["cluster"] == "Other folders", x["cluster"].lower(), x["folder"])):
        if s["cluster"] not in order:
            order.append(s["cluster"])
    return {"backend": info["backend"], "error": info["error"], "generated": t.isoformat(), "clusters": order, "sessions": items, "messages": msgs,
            "usage": _USAGE.get(wait=12)}


HUB = (400.0, 290.0)
RING = 170  # radius of a cluster's first row of sessions
ROW = 52  # between rows
SQUASH = 0.92  # the map is a little wider than tall


def cluster_shape(n_clusters: int, size: int) -> tuple[int, float]:
    """(sessions per row, the angle between two of them) for a cluster of `size` among `n_clusters`."""
    per_row = max(1, min(size, 6)) if size <= 12 else math.ceil(size / 2)
    return per_row, min(0.42, 0.8 * (2 * math.pi / max(n_clusters, 1)) / per_row)


def at(angle: float, r: float) -> tuple[float, float]:
    return HUB[0] + r * math.cos(angle), HUB[1] + r * math.sin(angle) * SQUASH


def node_positions(live: dict) -> dict[str, tuple[float, float]]:
    """Each session's place on the map: clusters round the hub, a cluster's sessions side by side on its arc."""
    pos: dict[str, tuple[float, float]] = {}
    n = max(len(live["clusters"]), 1)
    for ci, name in enumerate(live["clusters"]):
        group = [s for s in live["sessions"] if s["cluster"] == name]
        centre = -math.pi / 2 + 2 * math.pi * ci / n
        per_row, step = cluster_shape(n, len(group))
        for k, s in enumerate(group):
            row, col = divmod(k, per_row)
            width = min(per_row, len(group) - row * per_row)
            pos[s["id"]] = at(centre + (col - (width - 1) / 2) * step, RING + row * ROW)
    return pos


def live_map(ui, live: dict) -> str:
    pos = node_positions(live)
    parts = ['<svg class="hp-map" viewBox="0 70 800 450" role="img" aria-label="Claude sessions around a hub, grouped by space or brain, with arcs for messages between them">',
             '<defs><marker id="hp-arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0 0 L10 5 L0 10 z" class="hp-arrow"/></marker></defs>']
    n = max(len(live["clusters"]), 1)
    for ci, name in enumerate(live["clusters"]):
        angle = -math.pi / 2 + 2 * math.pi * ci / n
        size = sum(1 for s in live["sessions"] if s["cluster"] == name)
        per_row, _ = cluster_shape(n, size)
        x, y = at(angle, RING + ((size - 1) // per_row) * ROW + 62)
        anchor = "middle" if abs(math.cos(angle)) < 0.3 else "start" if math.cos(angle) > 0 else "end"
        (x1, y1), (x2, y2) = at(angle, 40), at(angle, RING - 30)
        parts.append(f'<line class="hp-spoke" x1="{x1:.0f}" y1="{y1:.0f}" x2="{x2:.0f}" y2="{y2:.0f}"/>'
                     f'<text class="hp-cluster" x="{x:.0f}" y="{y:.0f}" text-anchor="{anchor}">{e(name[:28])}</text>')
    pair: dict[tuple[str, str], dict] = {}
    for m in live["messages"]:
        if m["to"] and m["from"] in pos and m["to"] in pos and m["from"] != m["to"]:
            slot = pair.setdefault((m["from"], m["to"]), {"n": 0, "summary": m["summary"]})
            slot["n"] += 1
    for (a, b), v in pair.items():
        (x1, y1), (x2, y2) = pos[a], pos[b]
        cx, cy = (x1 + x2) / 2 * 0.45 + HUB[0] * 0.55, (y1 + y2) / 2 * 0.45 + HUB[1] * 0.55
        title = f'{v["n"]} message' + ("s" if v["n"] != 1 else "") + (f': {v["summary"]}' if v["summary"] else "")
        parts.append(f'<path class="hp-arc" d="M{x1:.0f} {y1:.0f} Q{cx:.0f} {cy:.0f} {x2:.0f} {y2:.0f}" marker-end="url(#hp-arrow)"><title>{e(title)}</title></path>')
    parts.append(f'<circle class="hp-hub" cx="{HUB[0]:.0f}" cy="{HUB[1]:.0f}" r="38"/>'
                 f'<text class="hp-hub-text" x="{HUB[0]:.0f}" y="{HUB[1] + 4:.0f}" text-anchor="middle">this Mac</text>')
    for s in live["sessions"]:
        x, y = pos[s["id"]]
        label = (s["name"] or Path(s["folder"]).name or s["id"])[:16]
        parts.append(f'<g class="hp-node" data-state="{e(s["state"])}"><title>{e(s["folder"] or s["name"])} ({e(s["state"])})</title>'
                     f'<circle cx="{x:.0f}" cy="{y:.0f}" r="15"/><text x="{x:.0f}" y="{y + 29:.0f}" text-anchor="middle">{e(label)}</text></g>')
    parts.append("</svg>")
    return "".join(parts)


def sessions_cards(ui, live: dict, t: dt.datetime) -> str:
    out = ""
    for name in live["clusters"]:
        rows = ""
        for s in sorted((x for x in live["sessions"] if x["cluster"] == name), key=lambda x: (ui.STATE_ORDER.get(x["state"], 2), x["folder"])):
            st, word = ui.STATE_SHOWN.get(s["state"], ui.STATE_SHOWN["unknown"])
            sub = s["subagents"]
            detail = ""
            if not s["tracked"]:
                detail = '<p class="row-sub meta">Subagents and messages not checked: no Claude session file matches this folder.</p>'
            elif sub["items"]:
                lis = "".join(
                    f'<li><span class="hp-sub" data-running="{"true" if x["running"] else "false"}">{"running" if x["running"] else "finished"}</span> '
                    f'{e(x["type"])}{": " + e(x["description"]) if x["description"] else ""} <span class="meta">{e(x["model"])} · {ui.when(x["last"], t, "meta")}</span></li>' for x in sub["items"])
                detail = f'<ul class="hp-subs">{lis}</ul>'
            sline = ""
            if s["tracked"]:
                sline = f'<span class="meta"> · {sub["running"]} subagent{"s" if sub["running"] != 1 else ""} running, {sub["finished_today"]} finished today</span>'
            shown = Path(s["folder"]).name if s["folder"] else "(folder unknown)"
            rows += (f'<li class="row"><span class="row-main"><span title="{e(s["folder"])}">{e(shown)}</span> <span class="meta">{e(s["name"])} · {e(s["brain"] or "no brain")}</span>{sline}</span>'
                     f'<span class="row-time">{ui.status(st, word)}</span>{detail}</li>')
        out += ui.card(name, f'<ul class="rows">{rows}</ul>', f'<span class="count">{sum(1 for x in live["sessions"] if x["cluster"] == name)}</span>')
    return out


def messages_card(ui, live: dict, t: dt.datetime) -> str:
    rows = ""
    for m in live["messages"]:
        to = e(m["to_name"]) + ("" if m["to"] else ' <span class="meta">(not a running session)</span>')
        rows += (f'<li class="row"><span class="row-main">{e(m["from_name"])} &rarr; {to}</span>{ui.when(m["at"], t)}'
                 + (f'<span class="row-sub">{e(m["summary"])}</span>' if m["summary"] else "") + "</li>")
    inner = f'<ul class="rows">{rows}</ul>' if rows else '<p class="empty">No message between sessions in the last 24 hours.</p>'
    inner += '<p class="note">Only who wrote to whom and the one-line summary are read, from the end of each session\'s transcript. A message itself is never read or shown.</p>'
    return ui.card("Messages between sessions", inner + source(ui, "the SendMessage calls (to, summary) in each session's transcript"))


def render_live(ui, t: dt.datetime) -> str:
    live = live_state(ui, t)
    if live["backend"] == "none":
        body = (f'<p class="problem">{ui.status("missing", "not checked")} No session backend: herdr is not answering and no tmux server is running, '
                "so running sessions cannot be listed.</p>")
    else:
        body = live_map(ui, live) if live["sessions"] else '<p class="empty">No Claude session is running.</p>'
        if live["error"]:
            body += ui.problem("the session list", contracts.BROKEN, live["error"])
        if live["backend"] == "tmux":
            body += '<p class="note">tmux cannot say whether a session is working or blocked, so none is shown as blocked, and it has no spaces: sessions are grouped by brain.</p>'
    body += source(ui, f"{live['backend']} (sessions), Claude's session files and each transcript's end (subagents, messages)")
    map_card = ui.card("Sessions", body, f'<span class="count">{ui.count_word(len(live["sessions"]), "session")}</span>')
    sub = f"{live['backend']} · {ui.count_word(len(live['sessions']), 'session')}" if live["backend"] != "none" else "no backend"
    page = (f'<div class="stack hp-live" data-hp-refresh="30">{map_card}<div class="cols">{sessions_cards(ui, live, t)}</div>'
            f'{messages_card(ui, live, t)}{usage_card(ui, live["usage"])}</div>')
    return ui.layout("Live", "live", sub, page)


# ---------------------------------------------------------------- the console's hooks


def home(ui, c: dict, t: dt.datetime, parts: dict) -> str:
    """Home with the pack on: the clock and search first, then what waits on you, the brains, and the blocks that
    need a pack or a flag. `parts` are the console's own Waiting, This Mac and Latest notes cards."""
    cfg = read_config()
    on = enabled()
    left = ""
    if "google" in on:
        left += calendar_card(ui, t)
    if "fleet" in on:
        left += devices_card(ui, t)
    left += browser_cards(ui, cfg) + parts["notes"]
    right = parts["mac"] + links_card(ui, c)
    return (f'<div class="stack"><div class="hp-top">{clock_card(ui, cfg, t)}{search_card(ui)}</div>{parts["waiting"]}{brains_card(ui, c, t)}'
            f'<div class="split"><div>{left}</div><div>{right}</div></div></div>')


def route(ui, parts: list[str], t: dt.datetime):
    """(content type, body) for a page this pack serves, else None."""
    if parts == ["live"]:
        return "text/html; charset=utf-8", render_live(ui, t)
    if parts == ["live.json"]:
        return "application/json; charset=utf-8", json.dumps(live_state(ui, t), indent=2, ensure_ascii=False) + "\n"
    return None


NAV = (("Live", "/live", "live"),)
PAGES = ("live",)
