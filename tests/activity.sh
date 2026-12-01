#!/usr/bin/env bash
# tests/activity.sh — bin/activity: the event log and the plan. Offline; everything is written in a temporary directory.
#
# Usage: ./tests/activity.sh
#
# Cases: (1) --help names usage and exit codes, exit 0 · (2) usage errors exit 2 and write nothing: an unknown flag,
# no command, a bad kind or status, an agent start without --model or with a model that is not a short name, an empty
# text, a --root that is no folder, a --since that is no timestamp · (3) the log: now, log and agent start/end write one
# JSON line each with exactly their fields, appended to <root>/.activity/events.jsonl, the same line on --json, nothing
# overwritten; any short model name is accepted; the root is the git top level when --root is missing; a log that cannot
# be written exits 1 · (4) events: --json is a list in order, --since keeps the later ones, a half-written last line and
# a non-event are skipped, no log is an empty list · (5) plan: TASKS.md as Now, Next and Later, items open or done with
# their due date, the Done section only counted, the Resume line left out, an unknown section not listed, a bad checkbox
# in errors · (6) plan never fails: no TASKS.md is kind none with no error, an unreadable TASKS.md is an error, exit 0
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
# SC2015: `ok` and `bad` never fail, so A && ok || bad is if-then-else here.
# shellcheck disable=SC2015
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
. tests/home.sh
command -v uv > /dev/null || { echo "uv is required (bin/activity is a uv script)" >&2; exit 1; }
command -v git > /dev/null || { echo "git is required" >&2; exit 1; }
TOOL="$PWD/bin/activity"

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
is()  { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
banner() { printf '\n%s\n' "== $1"; }

TMP="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-activity-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$TMP" "$CC_HOME"' EXIT
unset ACTIVITY_FILE

banner "(1) --help"
out="$("$TOOL" --help 2>&1)"; rc=$?
is "$rc" 0 "--help exits 0"
case "$out" in *"Usage:"*"Exit codes:"*) ok "--help prints Usage and Exit codes" ;; *) bad "--help lacks Usage or Exit codes" ;; esac

banner "(2) usage errors"
B="$TMP/brain"
mkdir -p "$B"
want2() { # <label> <args…>
  local label="$1"; shift
  "$TOOL" "$@" > /dev/null 2>&1; rc=$?
  is "$rc" 2 "$label exits 2"
}
want2 "an unknown flag" --no-such-flag
want2 "no command"
want2 "an unknown command" frobnicate
want2 "a bad kind" log shout "text" --root "$B"
want2 "a bad status" log note "text" --status maybe --root "$B"
want2 "an empty text" log note "  " --root "$B"
want2 "agent start without --model" agent start m1 "text" --role builder --root "$B"
want2 "agent start without --role" agent start m1 "text" --model sonnet --root "$B"
want2 "agent start with a model that has a space" agent start m1 "text" --model "big one" --role builder --root "$B"
want2 "a --root that is no folder" log note "text" --root "$TMP/nope"
want2 "a --since that is no timestamp" events --since yesterday --root "$B"
[ ! -e "$B/.activity" ] && ok "usage errors wrote nothing" || bad "a usage error wrote a log"

banner "(3) the log"
LOG="$B/.activity/events.jsonl"
"$TOOL" now "Reading the spec" --phase A --milestone M1 --root "$B" > "$TMP/o1"; rc=$?
is "$rc" 0 "now exits 0"
is "$(cat "$TMP/o1")" "logged now (main): Reading the spec" "now prints one short line"
"$TOOL" log decision "Use D1" --link plans/d1.md --phase A --status ok --root "$B" --json > "$TMP/o2"
"$TOOL" log note "by a helper" --actor m1-01 --root "$B" > /dev/null
"$TOOL" agent start m1-01 "Build the scope helper" --model sonnet --role implementer --phase A --root "$B" > /dev/null
"$TOOL" agent end m1-01 "built, 12 tests" --root "$B" > /dev/null
"$TOOL" agent start m1-02 "Try the thing" --model some-new-model-2 --role integrator --root "$B" > /dev/null
"$TOOL" agent end m1-02 --status fail --root "$B" > "$TMP/o3"; rc=$?
is "$rc" 0 "agent end without a summary exits 0"
is "$(cat "$TMP/o3")" "logged agent-end (m1-02): " "and prints its line"
is "$(wc -l < "$LOG" | tr -d ' ')" 7 "seven calls wrote seven lines"
python3 - "$LOG" "$TMP/o2" << 'EOF' && ok "each line has exactly its fields (empty ones dropped); --json prints the line written" || bad "the log lines are wrong"
import json, sys
lines = [json.loads(l) for l in open(sys.argv[1])]
printed = json.load(open(sys.argv[2]))
ts = [l.pop("ts") for l in lines]
assert all(len(t) == 25 and t[10] == "T" for t in ts), ts  # 2026-12-01T10:00:00+05:30
assert lines == [
    {"kind": "now", "actor": "main", "text": "Reading the spec", "phase": "A", "milestone": "M1"},
    {"kind": "decision", "actor": "main", "text": "Use D1", "phase": "A", "link": "plans/d1.md", "status": "ok"},
    {"kind": "note", "actor": "m1-01", "text": "by a helper"},
    {"kind": "agent-start", "actor": "m1-01", "model": "sonnet", "role": "implementer", "text": "Build the scope helper", "phase": "A"},
    {"kind": "agent-end", "actor": "m1-01", "status": "ok", "text": "built, 12 tests"},
    {"kind": "agent-start", "actor": "m1-02", "model": "some-new-model-2", "role": "integrator", "text": "Try the thing"},
    {"kind": "agent-end", "actor": "m1-02", "status": "fail"},
], lines
printed.pop("ts")
assert printed == lines[1], printed
EOF
# the root is the git top level when --root is missing, from a folder inside it
G="$TMP/gbrain"
mkdir -p "$G/sub/deeper"
git -C "$G" init -q 2> /dev/null
(cd "$G/sub/deeper" && "$TOOL" log step "from inside" > /dev/null)
[ -f "$G/.activity/events.jsonl" ] && [ ! -e "$G/sub/deeper/.activity" ] && ok "without --root the log goes to the git top level" || bad "the default root is wrong"
is "$("$TOOL" events --json --root "$G" | jq -r '.[0].text')" "from inside" "events reads what log wrote"
ACTIVITY_FILE="$TMP/other.jsonl" "$TOOL" log note "elsewhere" --root "$B" > /dev/null
[ -f "$TMP/other.jsonl" ] && [ "$(wc -l < "$LOG" | tr -d ' ')" = 7 ] && ok "ACTIVITY_FILE points the log elsewhere" || bad "ACTIVITY_FILE ignored"
# a log that cannot be written: the path is a folder
L="$TMP/lbrain"
mkdir -p "$L/.activity/events.jsonl"
"$TOOL" log note "x" --root "$L" > /dev/null 2> "$TMP/lerr"; rc=$?
is "$rc" 1 "a log that cannot be written exits 1"
case "$(cat "$TMP/lerr")" in *"cannot write"*) ok "and says so" ;; *) bad "no message: $(cat "$TMP/lerr")" ;; esac

banner "(4) events"
E="$TMP/ebrain"
mkdir -p "$E/.activity"
{
  printf '{"ts":"2026-12-01T09:00:00+00:00","kind":"step","actor":"main","text":"first"}\n'
  printf '\n'
  printf '{"ts":"2026-12-01T10:00:00+00:00","kind":"step","actor":"main","text":"second"}\n'
  printf '["not","an","event"]\n'
  printf '{"ts":"2026-12-01T11:00:00+00:00","kind":"step","actor":"main","text":"third"}\n'
  printf '{"ts":"2026-12-01T12:00:00+00:00","kind":"step","ac'
} > "$E/.activity/events.jsonl"
texts() { jq -r 'map(.text) | join(",")'; }
is "$("$TOOL" events --json --root "$E" | texts)" "first,second,third" "events --json: in order; a blank line, a non-event and a half-written last line skipped"
is "$("$TOOL" events --since 2026-12-01T09:30:00+00:00 --json --root "$E" | texts)" "second,third" "events --since keeps the later ones"
is "$("$TOOL" events --since 2026-12-01T11:00:00+00:00 --json --root "$E" | texts)" "" "events --since is exclusive"
is "$("$TOOL" events --root "$E" | head -1)" "2026-12-01T09:00:00+00:00 step (main): first" "events prints one line per event"
is "$("$TOOL" events --since 1970-01-01T00:00:00+00:00 --json --root "$E" | texts)" "first,second,third" "events --since the epoch is a timestamp, not a usage error"
U="$TMP/ubrain"
mkdir -p "$U"
"$TOOL" log note "$(printf 'a\342\200\250b')" --root "$U" > /dev/null
"$TOOL" log note "after" --root "$U" > /dev/null
is "$("$TOOL" events --json --root "$U" | jq -r 'length, .[0].text == "a\u2028b"' | tr '\n' ' ')" "2 true " "a U+2028 in the text survives the round trip (lines split on newline only)"
mkdir -p "$TMP/nolog"
is "$("$TOOL" events --json --root "$TMP/nolog")" "[]" "a brain with no log has no events"

banner "(5) plan from TASKS.md"
T="$TMP/tbrain"
mkdir -p "$T"
cat > "$T/TASKS.md" << 'EOF'
# Tasks

## Now
- [ ] **Resume here:** the last session left this
- [ ] Build the thing 📅 2026-12-05 #web
  continued on a second line
- [x] Ship the other thing ✅ 2026-11-30

## Next
- [ ] Plan the next thing
- [] a bad checkbox
- plain bullet, not a task

## Later
- [ ] Someday

## Ideas
- [ ] under an unknown section

## Done
- [x] Old one
- [x] Older one
EOF
"$TOOL" plan --json --root "$T" > "$TMP/tplan.json"; rc=$?
is "$rc" 0 "plan --json exits 0"
python3 - "$TMP/tplan.json" << 'EOF' && ok "plan: Now, Next and Later as three columns of open or done items with their due date; Done only counted; Resume line and unknown section left out" || bad "the plan is wrong"
import json, sys
p = json.load(open(sys.argv[1]))
assert list(p) == ["kind", "columns", "counts", "errors"], list(p)
assert p["kind"] == "tasks"
assert p["columns"] == [
    {"name": "Now", "items": [{"text": "Build the thing", "status": "open", "due": "2026-12-05"},
                               {"text": "Ship the other thing", "status": "done", "due": None}]},
    {"name": "Next", "items": [{"text": "Plan the next thing", "status": "open", "due": None}]},
    {"name": "Later", "items": [{"text": "Someday", "status": "open", "due": None}]},
], p["columns"]
assert p["counts"] == {"now": 1, "next": 1, "later": 1, "done": 3}, p["counts"]  # 2 in Done + 1 ticked in Now
assert len(p["errors"]) == 2, p["errors"]  # the bad checkbox, and the unknown section
assert any(e.startswith("TASKS.md:") and "checkbox" in e for e in p["errors"]), p["errors"]
assert any("Ideas" in e for e in p["errors"]), p["errors"]
EOF
is "$("$TOOL" plan --root "$T")" "TASKS.md: 1 now, 1 next, 1 later, 3 done; 2 problems" "plan (plain) is one summary line"

banner "(6) plan never fails"
N="$TMP/nbrain"
mkdir -p "$N"
"$TOOL" plan --json --root "$N" > "$TMP/n.json"; rc=$?
is "$rc" 0 "no TASKS.md: exit 0"
is "$(jq -c . "$TMP/n.json")" '{"kind":"none","columns":[],"counts":{"now":0,"next":0,"later":0,"done":0},"errors":[]}' "kind none, no columns, counts all 0, no error"
is "$("$TOOL" plan --root "$N")" "no plan: no TASKS.md" "no plan (plain) says so"
X="$TMP/xbrain"
mkdir -p "$X"
printf '\xff\xfe not utf-8\n' > "$X/TASKS.md"
"$TOOL" plan --json --root "$X" > "$TMP/x.json"; rc=$?
is "$rc" 0 "an unreadable TASKS.md: exit 0"
is "$(jq -r '.kind, (.errors | length)' "$TMP/x.json" | tr '\n' ' ')" "none 1 " "kind none with the problem in errors"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
