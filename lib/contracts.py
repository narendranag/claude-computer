"""Readers and writers for the seven files the console and the method read. See docs/CONTRACTS.md.

A uv script in bin/ imports it after cc, the same way (see bin/brains).

Every reader returns a Read: a status, the data it could use, and a reason when the status is not ok.
A reader never raises on bad input; a file that is missing, unparseable or from a newer release comes
back as a status, and "not checked" is never shown as a pass.

  ok       read and valid
  missing  there is no such file
  stale    valid, but older than its own fresh_for (summaries only)
  broken   unparseable or invalid; data holds whatever rows were usable, reason says why
  newer    a version this release does not know; data is empty

The seven: brains.toml, TASKS.md, .dashboard/state.json (version 1), summary/<name>.json, the machine
record machines/<host>.md, notify.jsonl, and a brain's .activity/events.jsonl. Writers exist for the two
that $CC_STATE holds (write_summary, append_notify), for state.json (write_dashboard_state, used by
`questions`) and for the activity log (append_activity, used by `activity` and `dashboard`); the others
have one writer each, named in docs/CONTRACTS.md.

Beside them, `read_pack_manifest` reads a pack's PACK.toml (docs/PACKS.md). That file, like packs.toml,
is configuration, not one of the seven: it has a reader because several tools need the same answer.
"""

from __future__ import annotations

import datetime as dt
import hashlib
import json
import os
import re
import tempfile
import tomllib
from pathlib import Path
from urllib.parse import urlsplit

import cc

OK, MISSING, STALE, BROKEN, NEWER = "ok", "missing", "stale", "broken", "newer"
INSTANCE = "claude-computer"  # the instance is always this brain, never listed in brains.toml
SLUG = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$")


class Read:
    """A reader's answer: status, the usable data, and why when the status is not ok."""

    __slots__ = ("status", "data", "reason")

    def __init__(self, status: str, data, reason: str = ""):
        self.status, self.data, self.reason = status, data, reason

    @property
    def ok(self) -> bool:
        return self.status == OK

    def to_dict(self) -> dict:
        return {"status": self.status, "reason": self.reason, "data": self.data}


def utc_now() -> dt.datetime:
    return dt.datetime.now(dt.timezone.utc).replace(microsecond=0)


def _iso(value) -> dt.datetime | None:
    """An ISO 8601 time as an aware datetime (a naive one is taken as UTC), else None."""
    if not isinstance(value, str):
        return None
    try:
        d = dt.datetime.fromisoformat(value)
    except ValueError:
        return None
    return d if d.tzinfo else d.replace(tzinfo=dt.timezone.utc)


def atomic_write(path: Path, text: str) -> None:
    """Write a temp file in the same folder, then rename it over the target."""
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="") as f:
            f.write(text)
        os.chmod(tmp, 0o644)
        os.replace(tmp, path)
    except BaseException:
        Path(tmp).unlink(missing_ok=True)
        raise


def _load_text(path: Path) -> tuple[str | None, Read | None]:
    """The file's text, or the Read to return instead."""
    if not path.is_file():
        return None, Read(MISSING, None, f"no file at {path}")
    try:
        return path.read_bytes().decode("utf-8"), None
    except (OSError, UnicodeDecodeError) as e:
        return None, Read(BROKEN, None, f"{path.name}: cannot read: {e}")


# ------------------------------------------------------------------ brains.toml


def instance_brain() -> dict:
    return {"name": INSTANCE, "path": str(cc.HOME), "dir": str(cc.HOME), "kind": "instance", "note": "", "links": {}, "health": ""}


def brain_dir(path: str) -> Path:
    return Path(path).expanduser()


def _web_url(url: str) -> bool:
    parts = urlsplit(url)
    return parts.scheme in ("http", "https") and bool(parts.netloc)


def read_brains(path: Path | None = None) -> Read:
    """The registered brains (never the instance). data: [{name, path, dir, kind, note, links, health}]."""
    p = Path(path) if path else cc.home_path("brains.toml")
    text, early = _load_text(p)
    if early:
        return Read(early.status, [], early.reason)
    try:
        doc = tomllib.loads(text)
    except tomllib.TOMLDecodeError as e:
        return Read(BROKEN, [], f"{p.name}: {e}")
    schema = doc.get("schema", 1)
    if isinstance(schema, bool) or not isinstance(schema, int) or schema < 1:
        return Read(BROKEN, [], f"{p.name}: schema must be a whole number from 1")
    if schema > 1:
        return Read(NEWER, [], f"{p.name}: schema {schema} is newer than this release reads (1)")
    entries = doc.get("brain", [])
    if not isinstance(entries, list) or not all(isinstance(e, dict) for e in entries):
        return Read(BROKEN, [], f"{p.name}: `brain` must be a list of [[brain]] tables")
    out: list[dict] = []
    problems: list[str] = []
    names: set[str] = {INSTANCE}
    dirs: set[str] = set()
    for i, e in enumerate(entries, 1):
        where = f"brain #{i}"
        name, bpath = e.get("name"), e.get("path")
        if not isinstance(name, str) or not SLUG.match(name):
            problems.append(f"{where}: name must be a slug (letters, digits, '.', '_', '-')")
            continue
        where = f"brain {name!r}"
        if name in names:
            problems.append(f"{where}: name is used twice" + (" (the instance is always claude-computer)" if name == INSTANCE else ""))
            continue
        if not isinstance(bpath, str) or not bpath.strip():
            problems.append(f"{where}: path is missing")
            continue
        if not (bpath.startswith("~") or os.path.isabs(bpath)):
            problems.append(f"{where}: path must be absolute or start with ~")
            continue
        resolved = str(brain_dir(bpath))
        if resolved in dirs:
            problems.append(f"{where}: path {bpath} is listed twice")
            continue
        kind, note, links = e.get("kind", "project"), e.get("note", ""), e.get("links", {})
        if not isinstance(kind, str) or not isinstance(note, str):
            problems.append(f"{where}: kind and note must be text")
            continue
        if not isinstance(links, dict) or not all(isinstance(k, str) and isinstance(v, str) for k, v in links.items()):
            problems.append(f"{where}: [brain.links] must map names to text")
            continue
        health = e.get("health", "")
        if not isinstance(health, str) or ("health" in e and not _web_url(health)):
            problems.append(f"{where}: health must be an http or https address")
            continue
        names.add(name)
        dirs.add(resolved)
        out.append({"name": name, "path": bpath, "dir": resolved, "kind": kind, "note": note, "links": links, "health": health})
    return Read(BROKEN if problems else OK, out, "; ".join(problems))


def all_brains(path: Path | None = None) -> tuple[list[dict], Read]:
    """The instance first, then the registered brains, and the registry's own Read."""
    r = read_brains(path)
    return [instance_brain(), *r.data], r


# ------------------------------------------------------------------ TASKS.md

SECTIONS = ("Now", "Next", "Later", "Done")
_CHECKBOX = re.compile(r"^- \[( |x|X)\](?: |$)")
_BOXISH = re.compile(r"^- \[.?\](?!\()")  # looks like a checkbox; `- [text](url)` is a link, not one
_HEADING = re.compile(r"^## (?!#)\s*(.*?)\s*$")
_DATE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
_MARK = {"due": "\U0001f4c5", "done": "✅"}  # 📅 and ✅
_TAG = re.compile(r"(?<!\S)#([A-Za-z0-9_/-]+)")


def _date_after(line: str, mark: str) -> tuple[str | None, bool]:
    """(the date after a marker, whether the marker is there and its date is bad)."""
    m = re.search(re.escape(mark) + r"\s*(\S*)", line)
    if not m:
        return None, False
    value = m.group(1).rstrip(".,;:)")
    try:
        if _DATE.match(value):
            dt.date.fromisoformat(value)
            return value, False
    except ValueError:
        pass
    return None, True


def tasks_parse(text: str) -> dict:
    """Parse a TASKS.md without losing a byte: every line is kept as it was, in lines.

    Returns {sha256, lines, sections, items, problems}. tasks_render(tasks_parse(t)) == t for any t.
    Lines this parser does not understand stay where they are; a console edit changes only the lines
    of the task it means, then renders. Line numbers in sections, items and problems are 1-based
    (items also carry `line` and `end` as 0-based slice bounds into lines).
    """
    lines = re.findall(r"[^\n]*\n|[^\n]+", text)
    sections: list[dict] = []
    items: list[dict] = []
    problems: list[dict] = []
    section: dict | None = None
    cur: dict | None = None
    in_comment = in_fence = False

    def problem(i: int, kind: str, msg: str) -> None:
        problems.append({"line": i + 1, "kind": kind, "msg": msg})

    for i, raw in enumerate(lines):
        line = raw.rstrip("\r\n").lstrip("﻿")
        stripped = line.strip()
        if in_comment:
            in_comment = "-->" not in line
            continue
        if stripped.startswith("```"):
            in_fence = not in_fence
            cur = None
            continue
        if in_fence:
            continue
        if stripped.startswith("<!--"):
            in_comment = "-->" not in line
            continue
        h = _HEADING.match(line)
        if h:
            cur = None
            name = h.group(1)
            canon = next((s for s in SECTIONS if s.lower() == name.lower()), None)
            section = {"name": canon or name, "known": canon is not None, "line": i + 1}
            sections.append(section)
            if canon is None:
                problem(i, "section", f"unknown section {name!r} (known: {', '.join(SECTIONS)}); its tasks are not listed")
            continue
        if _BOXISH.match(line):
            cur = None
            m = _CHECKBOX.match(line)
            if not m:
                problem(i, "checkbox", "bad checkbox: use `- [ ]` or `- [x]` followed by a space")
                continue
            body = line[m.end():]
            due, bad_due = _date_after(body, _MARK["due"])
            done_on, bad_done = _date_after(body, _MARK["done"])
            if bad_due:
                problem(i, "date", f"bad date after {_MARK['due']}: use YYYY-MM-DD")
            if bad_done:
                problem(i, "date", f"bad date after {_MARK['done']}: use YYYY-MM-DD")
            if section is None:
                problem(i, "section", "task before any `## ` section")
            tags = _TAG.findall(body)
            shown = _TAG.sub("", re.sub(r"[%s%s]\s*\S*" % (_MARK["due"], _MARK["done"]), "", body))
            cur = {
                "line": i, "end": i + 1, "section": section["name"] if section else None,
                "known": bool(section and section["known"]),
                "done": m.group(1) in ("x", "X"), "text": " ".join(shown.split()),
                "due": due, "done_on": done_on, "tags": tags,
            }
            items.append(cur)
            continue
        if cur is not None and line[:1] in (" ", "\t") and stripped:
            cur["end"] = i + 1
        elif cur is not None and stripped and line[:1] not in (" ", "\t"):
            cur = None
    return {"sha256": hashlib.sha256(text.encode("utf-8")).hexdigest(), "lines": lines,
            "sections": sections, "items": items, "problems": problems}


def tasks_render(parsed: dict) -> str:
    """The file's text, exactly as it was read."""
    return "".join(parsed["lines"])


def read_tasks(path: Path) -> Read:
    """A brain's TASKS.md. A bad line is a problem in the data, not a broken file: `tasks check` reports it."""
    text, early = _load_text(Path(path))
    if early:
        return early
    return Read(OK, tasks_parse(text))


def tasks_counts(parsed: dict) -> dict:
    """open: unchecked tasks in Now, Next or Later · now: unchecked in Now · due: open with a date · done."""
    live = [t for t in parsed["items"] if t["known"] and t["section"] != "Done"]
    open_ = [t for t in live if not t["done"]]
    return {"open": len(open_), "now": sum(1 for t in open_ if t["section"] == "Now"),
            "due": sum(1 for t in open_ if t["due"]), "done": sum(1 for t in parsed["items"] if t["done"])}


# ------------------------------------------------------------------ .dashboard/state.json (version 1)

DASH_STATUSES = ("pending", "in_progress", "done", "blocked", "cancelled")
DASH_DEFAULTS = ("proposed", "applied", "hold")
RESOLUTIONS = ("answered", "accepted", "parked", "dropped")
_DASH_ID = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$")


def question_is_open(q: dict) -> bool:
    """Open: no answer, and no resolution or one that is `parked`."""
    return not q.get("answer") and q.get("resolution") in (None, "parked")


def validate_dashboard_state(doc) -> tuple[str, list[str]]:
    """(status, reasons) for a parsed state.json: ok, broken or newer. Unknown keys are ignored."""
    if not isinstance(doc, dict):
        return BROKEN, ["the file is not a JSON object"]
    v = doc.get("version")
    if isinstance(v, bool) or not isinstance(v, int):
        return BROKEN, ["version is missing or not a whole number"]
    if v > 1:
        return NEWER, [f"version {v} is newer than this release reads (1)"]
    if v < 1:
        return BROKEN, [f"version {v} is not a version"]
    why: list[str] = []

    def text(row: dict, key: str, where: str, required: bool = True) -> None:
        if key not in row or row[key] is None:
            if required:
                why.append(f"{where}: {key} is missing")
        elif not isinstance(row[key], str):
            why.append(f"{where}: {key} must be text")

    def when(row: dict, key: str, where: str, required: bool = True) -> None:
        if key not in row or row[key] is None:
            if required:
                why.append(f"{where}: {key} is missing")
        elif _iso(row[key]) is None:
            why.append(f"{where}: {key} is not an ISO time")

    text(doc, "title", "state")
    text(doc, "goal", "state", required=False)
    when(doc, "created", "state")
    when(doc, "updated", "state")
    for section, fields in (
        ("tasks", ("title",)), ("questions", ("text",)), ("deliverables", ("label", "href")), ("blockers", ("text",)),
    ):
        rows = doc.get(section)
        if not isinstance(rows, list):
            why.append(f"{section} must be a list")
            continue
        seen: set[str] = set()
        for n, row in enumerate(rows, 1):
            if not isinstance(row, dict):
                why.append(f"{section} #{n}: not an object")
                continue
            rid = row.get("id")
            where = f"{section[:-1]} {rid!r}" if isinstance(rid, str) else f"{section} #{n}"
            if not isinstance(rid, str) or not _DASH_ID.match(rid):
                why.append(f"{where}: id must be letters, digits, '.', '_' or '-' (at most 64)")
            elif rid in seen:
                why.append(f"{where}: id is used twice")
            else:
                seen.add(rid)
            when(row, "since", where)
            for key in fields:
                text(row, key, where)
            if section == "tasks":
                text(row, "note", where, required=False)
                if row.get("status") not in DASH_STATUSES:
                    why.append(f"{where}: status must be one of {', '.join(DASH_STATUSES)}")
            elif section == "questions":
                for key in ("default", "answer", "answered_via"):
                    text(row, key, where, required=False)
                when(row, "answered_at", where, required=False)
                when(row, "acked_at", where, required=False)
                if row.get("default_state") not in (None, *DASH_DEFAULTS):
                    why.append(f"{where}: default_state must be one of {', '.join(DASH_DEFAULTS)}")
                if row.get("resolution") not in (None, *RESOLUTIONS):
                    why.append(f"{where}: resolution must be one of {', '.join(RESOLUTIONS)}")
            elif section == "deliverables":
                text(row, "note", where, required=False)
    return (BROKEN, why) if why else (OK, [])


def read_dashboard_state(path: Path) -> Read:
    text, early = _load_text(Path(path))
    if early:
        return early
    try:
        doc = json.loads(text)
    except json.JSONDecodeError as e:
        return Read(BROKEN, None, f"{Path(path).name}: not JSON: {e}")
    status, why = validate_dashboard_state(doc)
    return Read(status, doc if status == OK else None, "; ".join(why))


def write_dashboard_state(path: Path, doc: dict) -> None:
    """Write state.json atomically. Raises ValueError unless doc is a valid version 1 state.

    A caller reads the file with read_dashboard_state, changes the rows it means to, and passes the
    whole document back, so keys this release does not know are kept.
    """
    status, why = validate_dashboard_state(doc)
    if status != OK:
        raise ValueError("; ".join(why) or status)
    atomic_write(Path(path), json.dumps(doc, indent=2, ensure_ascii=False) + "\n")


# ------------------------------------------------------------------ summary/<name>.json


def summary_path(name: str) -> Path:
    return cc.state_path("summary", f"{name}.json")


def _check_summary(doc, name: str, now: dt.datetime) -> Read:
    if not isinstance(doc, dict):
        return Read(BROKEN, None, "the file is not a JSON object")
    schema = doc.get("schema")
    m = re.fullmatch(r"summary/(\d+)", schema) if isinstance(schema, str) else None
    if not m:
        return Read(BROKEN, None, 'schema must be "summary/1"')
    if int(m.group(1)) > 1:
        return Read(NEWER, None, f"schema {schema} is newer than this release reads (summary/1)")
    why: list[str] = []
    if doc.get("name") != name:
        why.append(f"name is {doc.get('name')!r}, not {name!r}")
    generated = _iso(doc.get("generated"))
    if generated is None:
        why.append("generated is not an ISO time")
    ff = doc.get("fresh_for")
    if isinstance(ff, bool) or not isinstance(ff, int) or ff <= 0:
        why.append("fresh_for must be a positive whole number of seconds")
    counts = doc.get("counts")
    if not isinstance(counts, dict) or not all(isinstance(k, str) and isinstance(n, int) and not isinstance(n, bool) for k, n in counts.items()):
        why.append("counts must map names to whole numbers")
    errors = doc.get("errors")
    if not isinstance(errors, list) or not all(isinstance(e, str) for e in errors):
        why.append("errors must be a list of text")
    if doc.get("href") is not None and not isinstance(doc.get("href"), str):
        why.append("href must be text")
    if why:
        return Read(BROKEN, None, "; ".join(why))
    age = (now - generated).total_seconds()
    if age > ff:
        return Read(STALE, doc, f"generated {int(age)} s ago; fresh for {ff} s")
    return Read(OK, doc)


def read_summary(name: str, now: dt.datetime | None = None, path: Path | None = None) -> Read:
    """summary/<name>.json in $CC_STATE. A missing summary is `missing`, never zero counts."""
    p = Path(path) if path else summary_path(name)
    text, early = _load_text(p)
    if early:
        return early
    try:
        doc = json.loads(text)
    except json.JSONDecodeError as e:
        return Read(BROKEN, None, f"{p.name}: not JSON: {e}")
    return _check_summary(doc, name, now or utc_now())


def read_summaries(now: dt.datetime | None = None) -> dict[str, Read]:
    """Every summary in $CC_STATE/summary, by name."""
    folder = cc.state_path("summary")
    names = sorted(p.stem for p in folder.glob("*.json") if SLUG.match(p.stem)) if folder.is_dir() else []
    return {n: read_summary(n, now) for n in names}


def write_summary(name: str, counts: dict, errors: list, fresh_for: int, href: str | None = None,
                  now: dt.datetime | None = None) -> Path:
    """Write summary/<name>.json atomically. Counts only, never message bodies. Raises ValueError on bad input."""
    if not SLUG.match(name):
        raise ValueError(f"summary name {name!r}: use letters, digits, '.', '_' or '-'")
    doc = {"schema": "summary/1", "name": name, "generated": (now or utc_now()).isoformat(),
           "fresh_for": fresh_for, "counts": counts, "errors": [str(e) for e in errors]}
    if href is not None:
        doc["href"] = href
    bad = _check_summary(doc, name, now or utc_now())
    if bad.status == BROKEN:
        raise ValueError(f"summary {name}: {bad.reason}")
    p = summary_path(name)
    atomic_write(p, json.dumps(doc, indent=2, ensure_ascii=False) + "\n")
    return p


# ------------------------------------------------------------------ machines/<host>.md


def machine_frontmatter(text: str) -> dict:
    m = re.match(r"^---\n(.*?)\n---\n", text, re.S)
    data: dict = {}
    if not m:
        return data
    for line in m.group(1).splitlines():
        if ":" not in line:
            continue
        k, v = line.split(":", 1)
        v = re.sub(r"\s+#.*$", "", v).strip()
        if v.startswith("[") and v.endswith("]"):
            data[k.strip()] = [x.strip() for x in v[1:-1].split(",") if x.strip()]
        else:
            data[k.strip()] = v
    return data


def _bullets(body: str) -> set[str]:
    out: set[str] = set()
    for line in body.splitlines():
        b = re.match(r"^\s*-\s+`([^`]+)`", line)
        if b:
            out.add(b.group(1).strip())
    return out


def checked_section(text: str, heading: str) -> set[str]:
    """First backticked token of each bullet under '## <heading> (checked)'."""
    m = re.search(rf"^## {re.escape(heading)} \(checked\)\s*$(.*?)(?=^## |\Z)", text, re.S | re.M)
    return _bullets(m.group(1)) if m else set()


def plain_section(text: str, heading: str) -> set[str]:
    """First backticked token of each bullet under '## <heading>' (a section read but not diffed)."""
    m = re.search(rf"^## {re.escape(heading)}\s*$(.*?)(?=^## |\Z)", text, re.S | re.M)
    return _bullets(m.group(1)) if m else set()


def read_machine(path: Path | None = None) -> Read:
    """A machine record. data: {frontmatter, checked: {heading: [items]}}. Default: this Mac's."""
    p = Path(path) if path else cc.machine_file()
    text, early = _load_text(p)
    if early:
        return early
    fm = machine_frontmatter(text)
    if not fm:
        return Read(BROKEN, {"frontmatter": {}, "checked": {}}, f"{p.name}: no front matter")
    schema = fm.get("schema", "1")
    if isinstance(schema, str) and schema.isdigit() and int(schema) > 1:
        return Read(NEWER, None, f"{p.name}: schema {schema} is newer than this release reads (1)")
    checked = {h: sorted(checked_section(text, h)) for h in re.findall(r"^## (.+?) \(checked\)\s*$", text, re.M)}
    if not fm.get("host"):
        return Read(BROKEN, {"frontmatter": fm, "checked": checked}, f"{p.name}: front matter has no host")
    return Read(OK, {"frontmatter": fm, "checked": checked})


# ------------------------------------------------------------------ PACK.toml

PACK_SLUG = re.compile(r"^[a-z][a-z0-9-]{0,39}$")
PACK_VERSION = re.compile(r"^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?$")
PACK_BREW = re.compile(r"^[A-Za-z0-9][A-Za-z0-9@._+/-]*$")
PACK_SECRET = re.compile(r"^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$")
PACK_CHANNEL = re.compile(r"^bin/[A-Za-z0-9][A-Za-z0-9._-]*$")
PACK_SCHEDULE = re.compile(r"^(interval:\d+|daily:\d{1,2}:\d{2}|weekly:[0-6]:\d{1,2}:\d{2}|watch:\S.*)$")


def _string_list(table: dict, key: str, ok, what: str, where: str, problems: list[str]) -> list[str]:
    """table[key] as a list of strings that all pass ok(); a fault is added to problems and the list is empty."""
    v = table.get(key, [])
    if not isinstance(v, list) or not all(isinstance(x, str) and x.strip() and ok(x) for x in v):
        problems.append(f"{where}: {key} must be a list of {what}")
        return []
    if len(set(v)) != len(v):
        problems.append(f"{where}: {key} lists one twice")
        return []
    return list(v)


def read_pack_manifest(path: Path) -> Read:
    """A pack's PACK.toml. data: {name, summary, version, dir, needs: {packs, brew, secrets, accounts},
    jobs: [{name, schedule, command}], notify: {channel}, ci: {keep}}. The folder holding it must be named for the
    pack. notify.channel is "" or the pack's tool, as bin/<tool>, that `notify --urgent` calls."""
    p = Path(path)
    text, early = _load_text(p)
    if early:
        return Read(early.status, None, early.reason)
    try:
        doc = tomllib.loads(text)
    except tomllib.TOMLDecodeError as e:
        return Read(BROKEN, {}, f"{p.parent.name}/{p.name}: {e}")
    where = f"{p.parent.name}/{p.name}"
    schema = doc.get("schema", 1)
    if isinstance(schema, bool) or not isinstance(schema, int) or schema < 1:
        return Read(BROKEN, {}, f"{where}: schema must be a whole number from 1")
    if schema > 1:
        return Read(NEWER, None, f"{where}: schema {schema} is newer than this release reads (1)")
    problems: list[str] = []
    name, summary, version = doc.get("name"), doc.get("summary"), doc.get("version")
    if not isinstance(name, str) or not PACK_SLUG.match(name):
        problems.append(f"{where}: name must be lowercase letters, digits and '-', starting with a letter")
    elif name != p.parent.name:
        problems.append(f"{where}: name {name!r} is not the folder's name")
    if not isinstance(summary, str) or not summary.strip():
        problems.append(f"{where}: summary is missing")
    if not isinstance(version, str) or not PACK_VERSION.match(version):
        problems.append(f"{where}: version must be MAJOR.MINOR.PATCH")
    needs = doc.get("needs", {})
    if not isinstance(needs, dict):
        problems.append(f"{where}: [needs] must be a table")
        needs = {}
    packs = _string_list(needs, "packs", lambda x: bool(PACK_SLUG.match(x)) and x != name, "other packs' names", where, problems)
    brew = _string_list(needs, "brew", lambda x: bool(PACK_BREW.match(x)), "Homebrew package names", where, problems)
    secrets = _string_list(needs, "secrets", lambda x: bool(PACK_SECRET.match(x)), "secret names as name.field", where, problems)
    accounts = _string_list(needs, "accounts", lambda x: True, "short descriptions", where, problems)
    jobs, seen = [], set()
    entries = doc.get("job", [])
    if not isinstance(entries, list) or not all(isinstance(j, dict) for j in entries):
        problems.append(f"{where}: `job` must be a list of [[job]] tables")
        entries = []
    for i, j in enumerate(entries, 1):
        jname, sched, cmd = j.get("name"), j.get("schedule"), j.get("command")
        if not isinstance(jname, str) or not PACK_SLUG.match(jname):
            problems.append(f"{where}: job #{i}: name must be lowercase letters, digits and '-'")
        elif jname in seen:
            problems.append(f"{where}: job {jname!r} is listed twice")
        elif not isinstance(sched, str) or not PACK_SCHEDULE.match(sched):
            problems.append(f"{where}: job {jname!r}: schedule must be interval:SECONDS, daily:HH:MM, weekly:DAY:HH:MM or watch:PATH")
        elif not isinstance(cmd, str) or not cmd.strip():
            problems.append(f"{where}: job {jname!r}: command is missing")
        else:
            seen.add(jname)
            jobs.append({"name": jname, "schedule": sched, "command": cmd})
    nt = doc.get("notify", {})
    channel = nt.get("channel", "") if isinstance(nt, dict) else ""
    if not isinstance(nt, dict):
        problems.append(f"{where}: [notify] must be a table")
    elif not isinstance(channel, str) or (channel and not PACK_CHANNEL.match(channel)):
        problems.append(f"{where}: notify.channel must be one of the pack's tools, as bin/<tool>")
        channel = ""
    ci = doc.get("ci", {})
    keep = _string_list(ci if isinstance(ci, dict) else {}, "keep", lambda x: True, "globs", where, problems)
    if not isinstance(ci, dict):
        problems.append(f"{where}: [ci] must be a table")
    data = {"name": name if isinstance(name, str) else p.parent.name, "summary": summary if isinstance(summary, str) else "",
            "version": version if isinstance(version, str) else "", "dir": str(p.parent),
            "needs": {"packs": packs, "brew": brew, "secrets": secrets, "accounts": accounts},
            "jobs": jobs, "notify": {"channel": channel}, "ci": {"keep": keep}}
    return Read(BROKEN if problems else OK, data, "; ".join(problems))


# ------------------------------------------------------------------ notify.jsonl

NOTIFY_KEEP = 2000


def notify_path() -> Path:
    return cc.state_path("notify.jsonl")


def _check_notify(e) -> str:
    if not isinstance(e, dict):
        return "not an object"
    for k in ("at", "host", "from", "brain", "text"):
        if not isinstance(e.get(k), str):
            return f"{k} must be text"
    if _iso(e["at"]) is None:
        return "at is not an ISO time"
    if not isinstance(e.get("urgent"), bool):
        return "urgent must be true or false"
    if e.get("href") is not None and not isinstance(e.get("href"), str):
        return "href must be text"
    return ""


def read_notify(path: Path | None = None) -> Read:
    """The log, oldest first. A line that is not JSON or not valid is skipped and counted in reason."""
    p = Path(path) if path else notify_path()
    text, early = _load_text(p)
    if early:
        return Read(early.status, [], early.reason)
    out: list[dict] = []
    bad: list[str] = []
    newer = 0
    for n, line in enumerate(text.splitlines(), 1):
        if not line.strip():
            continue
        try:
            e = json.loads(line)
        except json.JSONDecodeError:
            bad.append(f"line {n}: not JSON")
            continue
        v = e.get("v") if isinstance(e, dict) else None
        if isinstance(v, int) and not isinstance(v, bool) and v > 1:
            newer += 1
            continue
        if v != 1:
            bad.append(f"line {n}: v must be 1")
            continue
        why = _check_notify(e)
        if why:
            bad.append(f"line {n}: {why}")
            continue
        out.append(e)
    if bad:
        return Read(BROKEN, out, f"{len(bad)} bad line(s): " + "; ".join(bad[:5]))
    if newer:
        return Read(NEWER, out, f"{newer} line(s) are a newer version than this release reads (1) and were skipped")
    return Read(OK, out)


def append_notify(text: str, urgent: bool = False, href: str | None = None, brain: str = "", from_: str = "",
                  host: str | None = None, now: dt.datetime | None = None, path: Path | None = None) -> dict:
    """Append one line to the log, then trim it to the last NOTIFY_KEEP lines (temp file, then rename)."""
    entry = {"v": 1, "at": (now or utc_now()).isoformat(), "host": host or cc.host(), "from": from_,
             "brain": brain, "text": text, "urgent": bool(urgent), "href": href}
    p = Path(path) if path else notify_path()
    p.parent.mkdir(parents=True, exist_ok=True)
    fd = os.open(p, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o644)
    try:
        os.write(fd, (json.dumps(entry, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8"))
    finally:
        os.close(fd)
    lines = p.read_bytes().decode("utf-8", "replace").splitlines(keepends=True)
    if len(lines) > NOTIFY_KEEP:
        atomic_write(p, "".join(lines[-NOTIFY_KEEP:]))
    return entry


# ------------------------------------------------------------------ .activity/events.jsonl

def activity_path(root: Path) -> Path:
    """A brain's activity log. $ACTIVITY_FILE points it elsewhere (tests)."""
    return Path(os.environ.get("ACTIVITY_FILE") or Path(root) / ".activity" / "events.jsonl")


def append_activity(root: Path, **fields) -> dict:
    """Append one event and return it. `ts` is the local time; a field that is None or empty is left out.

    One os.write per line, so two writers (a session and a dashboard command) never interleave. Raises OSError
    when the file cannot be written: `activity` lets that fail the command, `dashboard` only warns.
    """
    ev = {"ts": dt.datetime.now().astimezone().isoformat(timespec="seconds")}
    ev.update({k: v for k, v in fields.items() if v not in (None, "")})
    path = activity_path(root)
    path.parent.mkdir(parents=True, exist_ok=True)
    fd = os.open(path, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o644)
    try:
        os.write(fd, (json.dumps(ev, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8"))
    finally:
        os.close(fd)
    return ev


def read_activity(root: Path) -> Read:
    """The log, oldest first. A blank line is ignored; a line that is not a JSON object with a text `ts` and `kind`
    (a half-written last line, say) is skipped and counted in reason, and the status is then broken."""
    text, early = _load_text(activity_path(root))
    if early:
        return Read(early.status, [], early.reason)
    out: list[dict] = []
    bad = 0
    for line in text.split("\n"):  # "\n" only: splitlines() also breaks on U+2028, which json.dumps leaves raw
        if not line.strip():
            continue
        try:
            ev = json.loads(line)
        except json.JSONDecodeError:
            bad += 1
            continue
        if isinstance(ev, dict) and isinstance(ev.get("kind"), str) and isinstance(ev.get("ts"), str):
            out.append(ev)
        else:
            bad += 1
    if bad:
        return Read(BROKEN, out, f"{bad} line(s) skipped: not an event")
    return Read(OK, out)
