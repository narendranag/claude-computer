#!/usr/bin/env bash
# tests/session-open.sh — bin/session-open and lib/sessions.py: open a Claude session in herdr or tmux, and list them.
#
# Usage: ./tests/session-open.sh
#
# herdr, tmux, claude and ccusage are stand-ins: scripts that log every call, one argument to a line, and
# answer from files in the work folder. The real tools are never run. The cases that matter most are about
# the brief: it reaches the backend as one argument, byte for byte, whatever it holds.
#
# Cases: (1) usage and the folder · (2) herdr: the calls, in order, and --dry-run · (3) the brief as one
# argument: quotes, $(), a leading dash, several lines, stdin · (4) tmux · (5) which backend wins, and none ·
# (6) one session per folder · (7) herdr not ready (a trust prompt), a tab that cannot be made · (8) agent
# names · (9) the listing: states, the brain a folder belongs to, only Claude · (10) ccusage's daily cost
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
# SC2015: `ok` and `bad` never fail, so A && ok || bad is if-then-else here.
# shellcheck disable=SC2015
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
command -v uv > /dev/null || { echo "uv is required (the tools are uv scripts)" >&2; exit 1; }
command -v jq > /dev/null || { echo "jq is required" >&2; exit 1; }
command -v python3 > /dev/null || { echo "python3 is required" >&2; exit 1; }

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-session-open-test.XXXXXX")" && pwd -P)"
. tests/home.sh
CC_STATE="$WORK/state"
export CC_STATE
unset XDG_STATE_HOME
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
check_exit() { if [ "$1" = "$2" ]; then ok "exit $2"; else bad "exit: want $1, got $2 ($(head -c 300 "$OUT" 2> /dev/null))"; fi; }
says() { if grep -qF -- "$1" "$OUT"; then ok "says: $1"; else bad "no '$1' in: $(head -c 300 "$OUT")"; fi; }
lacks() { if grep -qF -- "$1" "$OUT"; then bad "has '$1'"; else ok "no: $1"; fi; }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }

PATH="$ROOT/bin:$PATH"
OUT="$WORK/out.txt"
run() { "$@" > "$OUT" 2>&1; }
# logged <file> <line>: that exact line (one argument of a call) is in the log
logged() { if grep -qFx -- "  [$2]" "$1"; then ok "$3"; else bad "$3: '$2' is not an argument in $(basename "$1"): $(tail -8 "$1")"; fi; }
# calls <log>: the first two arguments of each call, in order, as `a b|c d`
calls() { awk '/^CALL$/ { if (n) print a " " b; n = 1; i = 0; a = b = ""; next } { i++; v = $0; sub(/^  \[/, "", v); sub(/\]$/, "", v); if (i == 1) a = v; if (i == 2) b = v } END { if (n) print a " " b }' "$1" | tr '\n' '|'; }

D="$WORK/proj/alpha"
mkdir -p "$D" "$WORK/proj/alpha/deeper" "$WORK/proj/beta" "$WORK/stub"
printf '[[brain]]\nname = "alpha"\npath = "%s"\n\n[[brain]]\nname = "deeper"\npath = "%s/deeper"\n' "$D" "$D" > "$CC_HOME/brains.toml"
# shellcheck disable=SC2016
{
  printf '#!/bin/sh\nprintf "CALL\\n" >> "%s/herdr.log"\nfor a in "$@"; do printf "  [%%s]\\n" "$a" >> "%s/herdr.log"; done\n' "$WORK" "$WORK"
  printf 'case "$1 $2" in\n'
  printf '  "agent list") [ -f "%s/herdr.agents" ] && cat "%s/herdr.agents" || exit 1 ;;\n' "$WORK" "$WORK"
  printf '  "tab create") [ -f "%s/herdr.notab" ] && { echo no >&2; exit 1; } ; echo %s ;;\n' "$WORK" "'{\"result\":{\"root_pane\":{\"pane_id\":\"w1:p9\"},\"tab\":{\"tab_id\":\"w1:t9\"}}}'"
  printf '  "agent wait") [ -f "%s/herdr.notready" ] && exit 1 || exit 0 ;;\n' "$WORK"
  printf 'esac\nexit 0\n'
} > "$WORK/stub/herdr"
# shellcheck disable=SC2016
{
  printf '#!/bin/sh\nprintf "CALL\\n" >> "%s/tmux.log"\nfor a in "$@"; do printf "  [%%s]\\n" "$a" >> "%s/tmux.log"; done\n' "$WORK" "$WORK"
  printf 'case "$1" in\n'
  printf '  list-sessions) [ -f "%s/tmux.up" ] && exit 0 || exit 1 ;;\n' "$WORK"
  printf '  list-panes) cat "%s/tmux.panes" ;;\n' "$WORK"
  printf '  new-window) echo %%7 ;;\n'
  printf 'esac\nexit 0\n'
} > "$WORK/stub/tmux"
# shellcheck disable=SC2016
printf '#!/bin/sh\n[ -f "%s/ccusage.json" ] && cat "%s/ccusage.json" || exit 1\n' "$WORK" "$WORK" > "$WORK/stub/ccusage"
printf '#!/bin/sh\nexit 0\n' > "$WORK/stub/claude"
chmod +x "$WORK"/stub/*
export CC_SESSIONS_HERDR="$WORK/stub/herdr" CC_SESSIONS_TMUX="$WORK/stub/tmux" CC_SESSIONS_CCUSAGE="$WORK/stub/ccusage" CC_SESSIONS_CLAUDE="$WORK/stub/claude"
HL="$WORK/herdr.log"
TL="$WORK/tmux.log"
reset() { : > "$HL"; : > "$TL"; rm -f "$WORK/herdr.agents" "$WORK/tmux.up" "$WORK/herdr.notready" "$WORK/herdr.notab" "$WORK/tmux.panes"; }

printf '\n(1) usage and the folder\n'
run session-open --help
check_exit 0 $?
says "session-open DIR"
says "one session per folder"
run session-open
check_exit 2 $?
run session-open "$D"
check_exit 2 $?
reset
printf '{"result":{"agents":[]}}\n' > "$WORK/herdr.agents"
run session-open "$WORK/nowhere" "brief"
check_exit 5 $?
says "no folder"
run session-open "$D" "   "
check_exit 2 $?
CC_SESSIONS_CLAUDE="$WORK/none" run session-open "$D" "brief"
check_exit 3 $?
says "missing dependency"
is "$(grep -c 'tab' "$HL")" "0" "none of those opened anything"

printf '\n(2) herdr: the calls, and --dry-run\n'
reset
printf '{"result":{"agents":[]}}\n' > "$WORK/herdr.agents"
run session-open --dry-run "$D" "Look at the tests"
check_exit 0 $?
says "herdr tab create --cwd $D --label alpha --no-focus"
says "herdr agent start alpha --kind claude --pane <new pane>"
says "<brief>"
lacks "Look at the tests"
is "$(calls "$HL")" "agent list|" "a dry run only looks (agent list)"
reset
printf '{"result":{"agents":[]}}\n' > "$WORK/herdr.agents"
run session-open "$D" "Look at the tests"
check_exit 0 $?
says "opened a herdr tab w1:p9"
is "$(calls "$HL")" "agent list|tab create|agent start|agent wait|agent prompt|" "list, tab, start, wait until idle, prompt: in that order"
logged "$HL" "$D" "the tab is in the folder"
logged "$HL" "alpha" "the tab and the agent take the folder's name"
logged "$HL" "w1:p9" "the agent starts in the new pane"
logged "$HL" "Look at the tests" "the brief is the last call's argument"
reset
printf '{"result":{"agents":[]}}\n' > "$WORK/herdr.agents"
session-open --json "$D" "x" > "$OUT" 2>&1
is "$(jq -r '[.backend, .id, .name, .briefed] | join(",")' "$OUT")" "herdr,w1:p9,alpha,true" "--json: backend, pane, name, briefed"

printf '\n(3) the brief is one argument, whatever it holds\n'
# shellcheck disable=SC2016
for brief in 'say "hi" and '"'"'bye'"'" 'cost $(touch '"$WORK"'/pwned) and `touch '"$WORK"'/pwned2` ; rm -rf / # *' '%s %d \n \\ end' '--dangerously-skip-permissions' '-p x'; do
  reset
  printf '{"result":{"agents":[]}}\n' > "$WORK/herdr.agents"
  want="$brief"
  case "$brief" in -*) want=" $brief" ;; esac # a leading dash gets a space, so no tool takes the brief for an option
  run session-open -- "$D" "$brief"
  check_exit 0 $?
  logged "$HL" "$want" "reaches herdr unchanged: $(printf '%s' "$brief" | head -c 40)"
done
[ ! -e "$WORK/pwned" ] && [ ! -e "$WORK/pwned2" ] && ok "nothing in a brief ran" || bad "a brief ran a command"
reset
printf '{"result":{"agents":[]}}\n' > "$WORK/herdr.agents"
# shellcheck disable=SC2016
printf 'first line\nsecond "line"\n\nthird $HOME\n' | session-open "$D" - > "$OUT" 2>&1
check_exit 0 $?
python3 - "$HL" << 'PY' > "$WORK/multi.txt" 2>&1
import sys
log = open(sys.argv[1], encoding="utf-8").read()
assert '  [first line\nsecond "line"\n\nthird $HOME]' in log, log[-300:]
print("ok")
PY
is "$(cat "$WORK/multi.txt")" "ok" "a brief from stdin keeps its lines, as one argument"

printf '\n(4) tmux\n'
reset
: > "$WORK/tmux.up"
: > "$WORK/tmux.panes"
run session-open --dry-run "$D" "Look at the tests"
check_exit 0 $?
says "tmux new-window -d -c $D -n alpha -P -F '#{pane_id}' --"
lacks "Look at the tests"
is "$(calls "$TL")" "list-sessions |list-panes -a|" "a dry run only looks"
reset
: > "$WORK/tmux.up"
: > "$WORK/tmux.panes"
run session-open "$D" "Look at the tests"
check_exit 0 $?
says "opened a tmux window %7"
is "$(calls "$TL")" "list-sessions |list-panes -a|new-window -d|" "list, then one new-window"
logged "$TL" "$D" "in the folder"
logged "$TL" "--" "the command follows --"
logged "$TL" "$WORK/stub/claude" "it runs claude"
logged "$TL" "Look at the tests" "the brief is one argument"
reset
: > "$WORK/tmux.up"
: > "$WORK/tmux.panes"
run session-open -- "$D" '-p "rm -rf /"'
check_exit 0 $?
logged "$TL" ' -p "rm -rf /"' "a brief that starts with - gets a space first, so claude cannot take it for a flag"
reset
: > "$WORK/tmux.up"
: > "$WORK/tmux.panes"
session-open --json "$D" "x" > "$OUT" 2>&1
is "$(jq -r '[.backend, .id, .briefed] | join(",")' "$OUT")" "tmux,%7,true" "--json for tmux"

printf '\n(5) which backend, and none\n'
reset
: > "$WORK/tmux.up"
: > "$WORK/tmux.panes"
printf '{"result":{"agents":[]}}\n' > "$WORK/herdr.agents"
run session-open "$D" "x"
says "herdr tab"
is "$(grep -c 'new-window' "$TL")" "0" "herdr answers: tmux is not used"
reset
printf 'not json\n' > "$WORK/herdr.agents"
: > "$WORK/tmux.up"
: > "$WORK/tmux.panes"
run session-open "$D" "x"
says "tmux window"
reset
run session-open "$D" "x"
check_exit 3 $?
says "no session backend"
CC_SESSIONS_HERDR="$WORK/none" CC_SESSIONS_TMUX="$WORK/none" run session-open "$D" "x"
check_exit 3 $?
says "no session backend"
CC_SESSIONS_HERDR="$WORK/none" CC_SESSIONS_TMUX="$WORK/none" run session-open --dry-run "$D" "x"
check_exit 3 $?

printf '\n(6) one session per folder\n'
reset
printf '{"result":{"agents":[{"agent":"claude","agent_status":"idle","cwd":"%s","name":"alpha","pane_id":"w1:p1"}]}}\n' "$D" > "$WORK/herdr.agents"
run session-open "$D" "x"
check_exit 1 $?
says "already runs in $D"
says "one session per folder"
is "$(grep -c 'tab' "$HL")" "0" "nothing was opened"
printf '{"result":{"agents":[{"agent":"claude","agent_status":"idle","cwd":"%s","name":"alpha","pane_id":"w1:p1"}]}}\n' "$D/deeper" > "$WORK/herdr.agents"
run session-open "$D" "x"
check_exit 0 $?
printf '{"result":{"agents":[{"agent":"codex","agent_status":"idle","cwd":"%s","name":"alpha","pane_id":"w1:p1"}]}}\n' "$D" > "$WORK/herdr.agents"
run session-open "$D" "x"
check_exit 0 $?
reset
: > "$WORK/tmux.up"
printf '%%1\t%s\tclaude\t@1\tw\n' "$D" > "$WORK/tmux.panes"
run session-open "$D" "x"
check_exit 1 $?
says "one session per folder"
is "$(grep -c 'new-window' "$TL")" "0" "nothing was opened in tmux"

printf '\n(7) herdr not ready, and a tab that cannot be made\n'
reset
printf '{"result":{"agents":[]}}\n' > "$WORK/herdr.agents"
: > "$WORK/herdr.notready"
run session-open "$D" "the brief"
check_exit 0 $?
says "not ready"
says "the brief was not sent"
is "$(grep -c '^CALL' "$HL")" "4" "list, tab, start, wait: and no prompt typed into whatever Claude is asking"
reset
printf '{"result":{"agents":[]}}\n' > "$WORK/herdr.agents"
: > "$WORK/herdr.notready"
session-open --json "$D" "x" > "$OUT" 2>&1
is "$(jq -r .briefed "$OUT")" "false" "--json says it was not briefed"
reset
printf '{"result":{"agents":[]}}\n' > "$WORK/herdr.agents"
: > "$WORK/herdr.notab"
run session-open "$D" "x"
check_exit 1 $?
says "could not open a tab"

printf '\n(8) agent names\n'
reset
mkdir -p "$WORK/proj/My App.v2" "$WORK/proj/9lives"
printf '{"result":{"agents":[{"agent":"claude","agent_status":"idle","cwd":"/elsewhere","name":"my-app-v2","pane_id":"w1:p1"}]}}\n' > "$WORK/herdr.agents"
run session-open "$WORK/proj/My App.v2" "x"
check_exit 0 $?
logged "$HL" "my-app-v2-2" "a name in use gets a number"
logged "$HL" "My App.v2" "the tab keeps the folder's own name"
reset
printf '{"result":{"agents":[]}}\n' > "$WORK/herdr.agents"
run session-open "$WORK/proj/9lives" "x"
logged "$HL" "s-9lives" "a name starts with a letter"

printf '\n(9) the listing\n'
reset
printf '{"result":{"agents":[
 {"agent":"claude","agent_status":"working","cwd":"%s","name":"a","pane_id":"w1:p1"},
 {"agent":"claude","agent_status":"blocked","cwd":"%s/deeper/x","name":"b","pane_id":"w1:p2"},
 {"agent":"claude","agent_status":"done","cwd":"%s/beta","name":"c","pane_id":"w1:p3"},
 {"agent":"claude","agent_status":"idle","cwd":"%s/beta","name":"d","pane_id":"w1:p4"},
 {"agent":"claude","agent_status":"surprise","cwd":"%s","name":"e","pane_id":"w1:p5"},
 {"agent":"claude","agent_status":"idle","name":"f","pane_id":"w1:p6"},
 {"agent":"codex","agent_status":"idle","cwd":"%s","name":"g","pane_id":"w1:p7"}]}}\n' "$D" "$D" "$WORK/proj" "$WORK/proj" "$D" "$D" > "$WORK/herdr.agents"
LISTING="$WORK/listing.json"
python3 -I - "$ROOT/lib" "$CC_HOME" > "$LISTING" 2>&1 << 'PY'
import json, os, sys
sys.path.insert(0, sys.argv[1])
os.environ["CC_HOME"] = sys.argv[2]
import contracts, sessions
print(json.dumps(sessions.list_sessions(contracts.all_brains()[0])))
PY
is "$(jq -r .backend "$LISTING")" "herdr" "the backend"
is "$(jq -r '.sessions | length' "$LISTING")" "6" "Claude only: the codex agent is left out"
is "$(jq -r '[.sessions[] | .state] | join(",")' "$LISTING")" "working,blocked,idle,idle,unknown,idle" "working, blocked, done and idle as idle, anything else unknown"
is "$(jq -r '[.sessions[] | .brain] | join(",")' "$LISTING")" "alpha,deeper,,,alpha," "the nearest registered folder at or above, else none"
is "$(jq -r '.sessions[1].id' "$LISTING")" "w1:p2" "the pane id"
reset
: > "$WORK/tmux.up"
printf '%%1\t%s\tclaude\t@1\twin-a\n%%2\t%s\tzsh\t@2\twin-b\n%%3\t%s/deeper\tclaude\t@3\twin-c\n%%4\t/tmp\t2.1.5\t@4\twin-d\n' "$D" "$D" "$D" > "$WORK/tmux.panes"
python3 -I - "$ROOT/lib" "$CC_HOME" > "$LISTING" 2>&1 << 'PY'
import json, os, sys
sys.path.insert(0, sys.argv[1])
os.environ["CC_HOME"] = sys.argv[2]
import contracts, sessions
print(json.dumps(sessions.list_sessions(contracts.all_brains()[0])))
PY
is "$(jq -r .backend "$LISTING")" "tmux" "tmux when herdr does not answer"
is "$(jq -r '[.sessions[] | .id] | join(",")' "$LISTING")" "%1,%3" "only the panes running claude"
is "$(jq -r '[.sessions[] | .state] | join(",")' "$LISTING")" "unknown,unknown" "tmux cannot tell the state"
is "$(jq -r '[.sessions[] | .brain] | join(",")' "$LISTING")" "alpha,deeper" "…and maps them to brains"

printf '\n(10) ccusage: today'"'"'s cost\n'
cost() {
  python3 -I - "$ROOT/lib" "$1" << 'PY'
import json, sys
sys.path.insert(0, sys.argv[1])
import sessions
print(json.dumps(sessions.cost_today(sys.argv[2])))
PY
}
printf '{"daily":[{"period":"2026-11-30","totalCost":1.5},{"period":"2026-12-01","totalCost":12.5}]}\n' > "$WORK/ccusage.json"
is "$(cost 2026-12-01 | jq -r '[.status, .cost] | join(",")')" "ok,12.5" "today's row"
is "$(cost 2026-12-02 | jq -r '[.status, .cost] | join(",")')" "ok,0.0" "a day with no row is zero, not unchecked"
printf '{"daily":[{"date":"2026-12-01","cost":3.25}]}\n' > "$WORK/ccusage.json"
is "$(cost 2026-12-01 | jq -r '.cost')" "3.25" "the older field names"
printf 'not json\n' > "$WORK/ccusage.json"
is "$(cost 2026-12-01 | jq -r '.status')" "not_checked" "an answer it cannot read is not a cost"
rm -f "$WORK/ccusage.json"
is "$(cost 2026-12-01 | jq -r '.status')" "not_checked" "ccusage failing is not a cost"
is "$(CC_SESSIONS_CCUSAGE="$WORK/none" cost 2026-12-01 | jq -r '.reason')" "ccusage is not installed" "no ccusage"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
