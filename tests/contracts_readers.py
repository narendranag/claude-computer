#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""The readers and writers in lib/contracts.py, against good, bad, stale and newer fixtures.

Run by tests/contracts.sh with the repo root as its one argument, in a throwaway CC_HOME and CC_STATE;
prints one line per check and exits 1 if any failed.
"""

import datetime as dt
import json
import os
import shutil
import sys
import tempfile
from pathlib import Path

root = Path(sys.argv[1])
work = Path(tempfile.mkdtemp(prefix="cc-contracts-py."))
os.environ["CC_HOME"] = str(work / "home")
os.environ["CC_STATE"] = str(work / "state")
sys.path.insert(0, str(root / "lib"))
import cc  # noqa: E402
import contracts as c  # noqa: E402

passed = failed = 0


def check(cond, label):
    global passed, failed
    if cond:
        passed += 1
        print(f"    ok   {label}")
    else:
        failed += 1
        print(f"    FAIL {label}", file=sys.stderr)


def status(r, want, label):
    check(r.status == want, f"{label}: {want}" if r.status == want else f"{label}: want {want}, got {r.status} ({r.reason})")


def put(name, text):
    p = work / name
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_bytes(text.encode("utf-8"))
    return p


NOW = dt.datetime(2026, 12, 1, 12, 0, 0, tzinfo=dt.timezone.utc)

print("\n(1) brains.toml")
status(c.read_brains(work / "nope.toml"), "missing", "no file")
good = put("b/good.toml", '''# comment
[[brain]]
name = "site"
path = "~/site"
kind = "project"
note = "the website"

[brain.links]
docs = "https://example.com"

[[brain]]
name = "ops"
path = "/srv/ops"
''')
r = c.read_brains(good)
status(r, "ok", "two brains")
check([b["name"] for b in r.data] == ["site", "ops"] and r.data[0]["links"] == {"docs": "https://example.com"}, "names, links")
check(r.data[1]["kind"] == "project" and r.data[0]["dir"] == str(Path("~/site").expanduser()), "kind defaults, ~ expands")
status(c.read_brains(put("b/empty.toml", "# nothing\n")), "ok", "no brains is fine")
r = c.read_brains(put("b/health.toml", '[[brain]]\nname="a"\npath="/x"\nhealth="https://example.com/api/health"\n[[brain]]\nname="b"\npath="/y"\n'))
status(r, "ok", "health is an optional key")
check(r.data[0].get("health") == "https://example.com/api/health" and r.data[1].get("health") == "", "health is read; absent means empty text")
check(c.instance_brain().get("health") == "", "the instance has no health URL")
for label, value in (("ftp", '"ftp://example.com/h"'), ("no scheme", '"example.com/h"'), ("not text", "5"), ("blank", '""')):
    r = c.read_brains(put("b/badhealth.toml", f'[[brain]]\nname="a"\npath="/x"\nhealth={value}\n'))
    check(r.status == "broken" and r.reason == "brain 'a': health must be an http or https address", f"health {label}: broken, and says why")
status(c.read_brains(put("b/bad.toml", "[[brain\nname =")), "broken", "not TOML")
status(c.read_brains(put("b/zero.toml", "")), "ok", "empty file")
r = c.read_brains(put("b/dup.toml", '[[brain]]\nname="a"\npath="/x"\n[[brain]]\nname="a"\npath="/y"\n'))
check(r.status == "broken" and len(r.data) == 1 and "twice" in r.reason, "duplicate name: broken, the first kept")
r = c.read_brains(put("b/dup2.toml", '[[brain]]\nname="a"\npath="/x"\n[[brain]]\nname="b"\npath="/x"\n'))
check(r.status == "broken" and len(r.data) == 1, "duplicate path: broken")
status(c.read_brains(put("b/rel.toml", '[[brain]]\nname="a"\npath="rel/x"\n')), "broken", "relative path")
status(c.read_brains(put("b/inst.toml", '[[brain]]\nname="claude-computer"\npath="/x"\n')), "broken", "the instance is never listed")
status(c.read_brains(put("b/slug.toml", '[[brain]]\nname="a b"\npath="/x"\n')), "broken", "name not a slug")
status(c.read_brains(put("b/new.toml", 'schema = 2\n[[brain]]\nname="a"\npath="/x"\n')), "newer", "newer schema")
status(c.read_brains(put("b/one.toml", 'schema = 1\n')), "ok", "schema 1")
status(c.read_brains(put("b/typo.toml", 'schema = "x"\n')), "broken", "schema not a number")
check(c.all_brains(good)[0][0]["name"] == "claude-computer" and len(c.all_brains(good)[0]) == 3, "the instance comes first")
status(c.read_brains(work / "b"), "missing", "a folder is not a file")

print("\n(2) TASKS.md")
FIXTURES = {
    "empty": "",
    "newline only": "\n",
    "no trailing newline": "## Now\n- [ ] last line without a newline",
    "template": "# Tasks\n\n<!-- One `- [ ]` per task. -->\n\n## Now\n\n## Next\n\n## Later\n\n## Done\n",
    "varied": "# Tasks\n\nIntro text.\n\n<!--\n- [ ] inside a comment\n-->\n\n## Now\n- [ ] first 📅 2026-12-01 #a #b/c\n  continuation line\n\n    deeper\n- [x] shipped ✅ 2026-11-30\n\n## Next\n- [ ] plain\n- not a task\n- [Docs](https://example.com) a link\n\n## Notes\n- [ ] in an unknown section\n\n```\n- [ ] in a fence\n```\n\n## Done\n- [x] old ✅ 2026-01-02\n",
    "crlf": "## Now\r\n- [ ] one\r\n  more\r\n\r\n## Done\r\n- [x] two\r\n",
    "bad lines": "- [ ] before any section\n## Now\n- [] no space\n- [y] wrong box\n- [ ]no gap\n- [ ] bad date 📅 2026-13-45\n- [x] bad done ✅ soon\n",
    "unicode and blank runs": "\n\n## Now\n\n\n- [ ] café — ☕ 📅 2026-12-24\n\n\n\n## later\n- [ ] lower-case heading\n﻿",
    "no heading marks": "just words\nand more words\n",
}
for label, text in FIXTURES.items():
    p = c.tasks_parse(text)
    check(c.tasks_render(p) == text, f"round trip, byte for byte: {label}")
for f in (root / "TASKS.md", root / "templates" / "instance" / "TASKS.md"):
    text = f.read_bytes().decode("utf-8")
    check(c.tasks_render(c.tasks_parse(text)) == text, f"round trip: {f.relative_to(root)}")
check(c.tasks_parse("abc")["sha256"] == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "sha256 of the raw text")
check(c.tasks_parse("a")["sha256"] != c.tasks_parse("a\n")["sha256"], "sha256 changes with one byte")

p = c.tasks_parse(FIXTURES["varied"])
items = p["items"]
check([i["text"] for i in items if i["known"]] == ["first", "shipped", "plain", "old"], "the tasks, tags and dates taken out of the text")
first = items[0]
check(first["due"] == "2026-12-01" and first["tags"] == ["a", "b/c"] and first["section"] == "Now" and not first["done"], "due date, tags, section")
check(first["end"] - first["line"] == 4, "an indented line (and a deeper one after a blank) belongs to the task above")
check(items[1]["done"] and items[1]["done_on"] == "2026-11-30", "done task with its date")
check(all("inside" not in i["text"] and "fence" not in i["text"] for i in items), "comments and code fences hold no tasks")
check(sum(1 for i in items if not i["known"]) == 1, "a task in an unknown section is read but not known")
check([x["kind"] for x in p["problems"]] == ["section"], "problems: only the unknown section")
check(c.tasks_counts(p) == {"open": 2, "now": 1, "due": 1, "done": 2}, f"counts {c.tasks_counts(p)}")
p = c.tasks_parse(FIXTURES["bad lines"])
kinds = sorted(x["kind"] for x in p["problems"])
check(kinds == ["checkbox", "checkbox", "checkbox", "date", "date", "section"], f"bad lines flagged: {kinds}")
check([x["line"] for x in p["problems"] if x["kind"] == "checkbox"] == [3, 4, 5], "bad checkboxes with their line numbers")
check(c.tasks_parse(FIXTURES["unicode and blank runs"])["sections"][1]["name"] == "Later", "a heading matches its section in any case")
check(c.tasks_parse(FIXTURES["no trailing newline"])["items"][0]["text"] == "last line without a newline", "last line without a newline")
t = put("t/TASKS.md", FIXTURES["varied"])
status(c.read_tasks(t), "ok", "a TASKS.md")
status(c.read_tasks(work / "t" / "none.md"), "missing", "no TASKS.md")
(work / "t" / "latin.md").write_bytes(b"## Now\n- [ ] caf\xe9\n")
status(c.read_tasks(work / "t" / "latin.md"), "broken", "not UTF-8")

print("\n(3) .dashboard/state.json, version 1")


def state(**over):
    s = {"version": 1, "title": "T", "goal": "", "created": "2026-11-29T10:00:00+00:00", "updated": "2026-11-29T10:00:00+00:00",
         "tasks": [{"id": "a", "title": "A", "status": "pending", "since": "2026-11-29T10:00:00+00:00"}],
         "questions": [{"id": "q", "text": "Q?", "default": "d", "default_state": "hold", "since": "2026-11-29T10:00:00+00:00"}],
         "deliverables": [{"id": "d", "label": "L", "href": "https://example.com", "since": "2026-11-29T10:00:00+00:00"}],
         "blockers": [{"id": "b", "text": "B", "since": "2026-11-29T10:00:00+00:00"}]}
    s.update(over)
    return s


def dash(doc, name="state.json"):
    return c.read_dashboard_state(put(f"d/{name}", json.dumps(doc)))


status(dash(state()), "ok", "a valid state")
status(c.read_dashboard_state(work / "d" / "none.json"), "missing", "no state.json")
status(c.read_dashboard_state(put("d/junk.json", "{nope")), "broken", "not JSON")
status(c.read_dashboard_state(put("d/list.json", "[]")), "broken", "not an object")
status(dash(state(version=2)), "newer", "version 2")
status(dash({k: v for k, v in state().items() if k != "version"}), "broken", "no version")
status(dash(state(version="1")), "broken", "version as text")
status(dash(state(tasks=[{"id": "a", "title": "A", "status": "nope", "since": "2026-11-29T10:00:00+00:00"}])), "broken", "bad task status")
status(dash(state(tasks="x")), "broken", "tasks not a list")
status(dash(state(updated="yesterday")), "broken", "updated not a time")
status(dash(state(title=3)), "broken", "title not text")
dup = state()
dup["blockers"] = dup["blockers"] * 2
status(dash(dup), "broken", "an id used twice")
q = state()
q["questions"][0].update(resolution="accepted", answered_at="2026-11-29T11:00:00+00:00", answered_via="console", acked_at="2026-11-29T11:05:00+00:00", answer="yes")
status(dash(q), "ok", "a question with resolution, answered_at, answered_via, acked_at")
q["questions"][0]["resolution"] = "maybe"
status(dash(q), "broken", "an unknown resolution")
q["questions"][0].update(resolution="parked", acked_at="soon")
status(dash(q), "broken", "acked_at not a time")
status(dash({**state(), "future_field": 1}), "ok", "unknown keys are ignored")
check(c.question_is_open({"text": "x"}), "open: no answer, no resolution")
check(c.question_is_open({"resolution": "parked"}), "open: parked")
check(not c.question_is_open({"resolution": "accepted"}), "not open: accepted")
check(not c.question_is_open({"resolution": "dropped"}), "not open: dropped")
check(not c.question_is_open({"answer": "yes"}), "not open: answered")
check(not c.question_is_open({"answer": "yes", "resolution": "parked"}), "not open: answered even if parked")

print("\n(4) summary/<name>.json")
status(c.read_summary("mail", NOW), "missing", "no summary is missing, not zero")
p = c.write_summary("mail", {"unread": 3, "waiting": 0}, ["token expired"], 3600, href="https://example.com/mail", now=NOW)
check(p == work / "state" / "summary" / "mail.json" and p.is_file(), "written under $CC_STATE/summary")
check([f.name for f in p.parent.iterdir()] == ["mail.json"], "no temp file left behind")
r = c.read_summary("mail", NOW + dt.timedelta(seconds=60))
check(r.status == "ok" and r.data["counts"] == {"unread": 3, "waiting": 0} and r.data["href"] == "https://example.com/mail", "read back, fresh")
r = c.read_summary("mail", NOW + dt.timedelta(seconds=3601))
check(r.status == "stale" and r.data["counts"]["unread"] == 3, "stale: past fresh_for, data kept")
c.write_summary("plain", {}, [], 60, now=NOW)
check("href" not in json.loads((work / "state/summary/plain.json").read_text()), "href is optional")
for bad, why in ((lambda: c.write_summary("a b", {}, [], 60), "name not a slug"), (lambda: c.write_summary("x", {}, [], 0), "fresh_for of 0"),
                 (lambda: c.write_summary("x", {"n": "many"}, [], 60), "a count that is not a number")):
    try:
        bad()
        check(False, f"write refused: {why}")
    except ValueError:
        check(True, f"write refused: {why}")
sp = work / "state" / "summary"
good_doc = json.loads((sp / "mail.json").read_text())
(sp / "wrongname.json").write_text(json.dumps(good_doc))
status(c.read_summary("wrongname", NOW), "broken", "name does not match the file")
(sp / "v2.json").write_text(json.dumps({**good_doc, "name": "v2", "schema": "summary/2"}))
status(c.read_summary("v2", NOW), "newer", "newer schema")
(sp / "v0.json").write_text(json.dumps({**good_doc, "name": "v0", "schema": "other"}))
status(c.read_summary("v0", NOW), "broken", "unknown schema")
(sp / "junk.json").write_text("not json")
status(c.read_summary("junk", NOW), "broken", "not JSON")
(sp / "nogen.json").write_text(json.dumps({**good_doc, "name": "nogen", "generated": "later"}))
status(c.read_summary("nogen", NOW), "broken", "generated not a time")
(sp / "err.json").write_text(json.dumps({**good_doc, "name": "err", "errors": [1]}))
status(c.read_summary("err", NOW), "broken", "errors not text")
check(set(c.read_summaries(NOW)) == {"mail", "plain", "wrongname", "v2", "v0", "junk", "nogen", "err"}, "read_summaries lists every file by name")

print("\n(5) machines/<host>.md")
example = root / "templates" / "instance" / "machines" / "_example.md"
r = c.read_machine(example)
check(r.status == "ok" and r.data["frontmatter"]["host"] == "example-laptop" and r.data["frontmatter"]["brewfile_layers"] == ["base", "extras"], "the example machine file")
check(r.data["checked"]["Brew"] == ["example-formula"] and "launchd jobs" in r.data["checked"], "its (checked) sections")
text = example.read_text()
check(c.checked_section(text, "Brew") == {"example-formula"} and c.plain_section(text, "Identity") == set(), "checked_section and plain_section")
status(c.read_machine(work / "m" / "none.md"), "missing", "no machine file")
status(c.read_machine(put("m/nofm.md", "# just prose\n- `x`\n")), "broken", "no front matter")
status(c.read_machine(put("m/nohost.md", "---\nrole: client\n---\n# x\n")), "broken", "no host in the front matter")
status(c.read_machine(put("m/new.md", "---\nhost: a\nschema: 2\n---\n")), "newer", "newer schema")
r = c.read_machine(put("m/odd.md", "---\nhost: a # comment\n---\n## Ports (checked)\n- `22`\n- not backticked\n- `80` web\n## Other\n- `99`\n"))
check(r.ok and r.data["frontmatter"]["host"] == "a" and r.data["checked"] == {"Ports": ["22", "80"]}, "bullets: first backticked token; other sections ignored")

print("\n(6) notify.jsonl")
log = work / "state" / "notify.jsonl"
status(c.read_notify(log), "missing", "no log")
e = c.append_notify("hello\nsecond line", urgent=True, href="https://example.com", brain="site", from_="cli", host="mac1", now=NOW)
check(e["v"] == 1 and e["urgent"] is True and e["host"] == "mac1" and e["href"] == "https://example.com", "an entry")
check(len(log.read_text().splitlines()) == 1, "one line, newlines escaped")
c.append_notify("two", now=NOW, host="mac1")
r = c.read_notify(log)
check(r.status == "ok" and [x["text"] for x in r.data] == ["hello\nsecond line", "two"] and r.data[1]["href"] is None, "read back in order")
with log.open("a") as f:
    f.write("not json\n" + json.dumps({"v": 1, "text": 5}) + "\n\n")
r = c.read_notify(log)
check(r.status == "broken" and len(r.data) == 2 and "2 bad line" in r.reason, "bad lines skipped and counted; good ones kept")
with log.open("a") as f:
    f.write(json.dumps({"v": 2, "anything": 1}) + "\n")
log.write_text("".join(json.dumps({"v": 1, "at": NOW.isoformat(), "host": "h", "from": "f", "brain": "", "text": str(i), "urgent": False, "href": None}) + "\n" for i in range(1999)))
c.append_notify("2000th", now=NOW, host="h")
check(len(log.read_text().splitlines()) == 2000, "2,000 lines kept as they are")
c.append_notify("2001st", now=NOW, host="h")
c.append_notify("2002nd", now=NOW, host="h")
lines = log.read_text().splitlines()
check(len(lines) == 2000 and json.loads(lines[-1])["text"] == "2002nd" and json.loads(lines[0])["text"] == "2", "trimmed to the last 2,000, newest kept")
check([f.name for f in log.parent.iterdir() if f.name.startswith(".")] == [], "no temp file left behind")
log.write_text(json.dumps({"v": 2, "x": 1}) + "\n")
status(c.read_notify(log), "newer", "a line from a newer version")
log.write_text("")
status(c.read_notify(log), "ok", "an empty log")

print("\n(6b) PACK.toml")
GOOD_PACK = ('name = "demo"\nsummary = "A demo pack."\nversion = "1.2.3"\n\n[needs]\npacks = ["base"]\nbrew = ["jq", "homebrew/cask/foo"]\n'
             'secrets = ["demo.api_key"]\naccounts = ["A demo account"]\n\n[[job]]\nname = "tick"\nschedule = "interval:300"\ncommand = "demo-tool tick"\n\n[ci]\nkeep = ["packs/demo/*"]\n')
status(c.read_pack_manifest(work / "packs" / "none" / "PACK.toml"), "missing", "no manifest")
r = c.read_pack_manifest(put("packs/demo/PACK.toml", GOOD_PACK))
check(r.ok and r.data["name"] == "demo" and r.data["needs"]["packs"] == ["base"] and r.data["needs"]["secrets"] == ["demo.api_key"]
      and r.data["jobs"] == [{"name": "tick", "schedule": "interval:300", "command": "demo-tool tick"}] and r.data["ci"]["keep"] == ["packs/demo/*"],
      "a good manifest, every field read")
r = c.read_pack_manifest(put("packs/min/PACK.toml", 'name = "min"\nsummary = "Small."\nversion = "0.1.0"\n'))
check(r.ok and r.data["needs"] == {"packs": [], "brew": [], "secrets": [], "accounts": []} and r.data["jobs"] == [], "needs, jobs and ci are optional")
r = c.read_pack_manifest(put("packs/extra/PACK.toml", 'name = "extra"\nsummary = "s"\nversion = "1.0.0"\nfuture = 1\n[needs]\nnew_kind = ["x"]\n'))
check(r.ok, "unknown keys are ignored")
status(c.read_pack_manifest(put("packs/syn/PACK.toml", "name = \n")), "broken", "unparseable TOML")
status(c.read_pack_manifest(put("packs/other/PACK.toml", GOOD_PACK)), "broken", "the name is not the folder's")
status(c.read_pack_manifest(put("packs/new/PACK.toml", GOOD_PACK.replace('name = "demo"', 'schema = 2\nname = "new"'))), "newer", "a newer schema")
for label, old, new in [("no summary", 'summary = "A demo pack."\n', ""), ("a bad version", "1.2.3", "one"),
                        ("a secret without a field", "demo.api_key", "demo"), ("a brew name with a space", '"jq"', '"j q"'),
                        ("a bad schedule", "interval:300", "every day"), ("a job without a command", 'command = "demo-tool tick"', ""),
                        ("a pack that needs itself", 'packs = ["base"]', 'packs = ["demo"]')]:
    r = c.read_pack_manifest(put("packs/demo/PACK.toml", GOOD_PACK.replace(old, new)))
    check(r.status == "broken" and r.reason, f"broken: {label}")
r = c.read_pack_manifest(put("packs/demo/PACK.toml", GOOD_PACK.replace("interval:300", "every day")))
check(r.data["name"] == "demo" and r.data["jobs"] == [] and r.data["needs"]["packs"] == ["base"], "a broken manifest still returns the parts that were usable")

print("\n(7) the roots")
check(cc.state_path("summary", "x.json") == work / "state" / "summary" / "x.json", "state_path follows CC_STATE")

shutil.rmtree(work, ignore_errors=True)
print(f"\n{passed} passed, {failed} failed")
sys.exit(1 if failed else 0)
