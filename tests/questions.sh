#!/usr/bin/env bash
# tests/questions.sh — bin/questions: how the owner ends the questions sessions ask (docs/CONTRACTS.md).
#
# Usage: ./tests/questions.sh
#
# Everything runs in a throwaway CC_HOME, CC_STATE and work folder with two fake brains (site, api)
# registered next to the instance. The dashboards are made with the product's own `dashboard`, so the
# questions, the page and the contract are the real ones.
#
# Cases: (1) list: every brain, applied questions hidden, a brain by name or by a folder inside it ·
# (2) answer · (3) accept, with and without ids and --except · (4) park, unpark and drop ·
# (5) reopen, and its refusal once the session has acknowledged · (6) inbox, --ack and --hook ·
# (7) unknown keys kept, no temp files left, the page redrawn, a failed render only a warning ·
# (8) `dashboard question --answer` and `init --replace` follow the same rule ·
# (9) usage and unknown names · (10) the SessionStart hook says nothing when there is nothing to report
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

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-questions-test.XXXXXX")" && pwd -P)"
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

SITE="$WORK/p/site"
API="$WORK/p/api"
mkdir -p "$SITE/sub" "$API" "$WORK/p/stray"
echo "# site" > "$SITE/CLAUDE.md"
echo "# api" > "$API/CLAUDE.md"
brains add "$SITE" > /dev/null
brains add "$API" > /dev/null

dsh() { local dir="$1"; shift; dashboard --dir "$dir" "$@" > /dev/null 2>&1; }
# field <brain dir> <question id> <jq path>: one field of a question, or "null"
field() { jq -r --arg id "$2" ".questions[] | select(.id == \$id) | $3 // \"null\"" "$1/.dashboard/state.json"; }
ids_of() { jq -r '[.[] | .brain + "/" + .id] | sort | join(",")' "$OUT"; }
page() { cat "$1/.dashboard/index.html"; }

dsh "$SITE" init "Site"
dsh "$SITE" question q1 "Ship it?" --default "yes" --hold
dsh "$SITE" question q2 "Which colour?" --default "blue"
dsh "$SITE" question q3 "Auto-chosen" --default "x" --applied
dsh "$SITE" question q4 "Nothing proposed" --hold
dsh "$SITE" question q5 "Drop me" --default "z" --hold
dsh "$API" init "Api"
dsh "$API" question a1 "Rotate keys?" --default "later" --hold
dsh "$API" question a2 "Add the index?" --default "yes"
dsh "$CC_HOME" init "Instance"
dsh "$CC_HOME" question c1 "Update now?" --default "no" --hold
# keys this release does not know, which no write may drop
S="$SITE/.dashboard/state.json"
jq '.x_note = "keep me" | .questions[0].extra = {"a": 1}' "$S" > "$WORK/s.json" && cp "$WORK/s.json" "$S"

printf '\n(1) list\n'
run questions list --json
check_exit 0 $?
is "$(ids_of)" "api/a1,api/a2,claude-computer/c1,site/q1,site/q2,site/q4,site/q5" "every brain's open questions, the applied q3 left out"
is "$(jq -r '.[] | select(.id == "q1") | .default_state' "$OUT")" "hold" "a row carries its default_state"
run questions list site
check_exit 0 $?
says "Ship it?"
says "default: yes"
lacks "Auto-chosen"
lacks "Rotate keys?"
run questions list --json "$SITE/sub"
is "$(ids_of)" "site/q1,site/q2,site/q4,site/q5" "a folder inside a brain names the brain"
(cd "$SITE" && questions list api > "$OUT" 2>&1)
says "Rotate keys?"
(cd "$SITE" && questions list --json . > "$OUT" 2>&1)
is "$(ids_of)" "site/q1,site/q2,site/q4,site/q5" "'.' is the brain you are in"
run questions list --json "$WORK/p/stray"
check_exit 5 $?
says "no brain"
run questions list --parked
says "nothing parked"

printf '\n(2) answer\n'
page "$SITE" | grep -qF "Ship it?" && ok "the page shows q1 before" || bad "q1 not on the page before"
run questions answer site q1 "go ahead"
check_exit 0 $?
says "answered site/q1"
is "$(field "$SITE" q1 .resolution)" "answered" "resolution"
is "$(field "$SITE" q1 .answer)" "go ahead" "answer"
is "$(field "$SITE" q1 .answered_via)" "chat" "answered_via defaults to chat"
field "$SITE" q1 .answered_at | grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}[+-][0-9]{2}:[0-9]{2}$' && ok "answered_at is local ISO time with an offset" || bad "answered_at: $(field "$SITE" q1 .answered_at)"
page "$SITE" | grep -qF "Ship it?" && bad "q1 still on the page" || ok "the page was redrawn without q1"
run questions answer site q1 "again"
check_exit 1 $?
says "already answered"
run questions answer site q3 "no"
check_exit 5 $?
run questions answer site nope "x"
check_exit 5 $?
run questions answer site q4 "   "
check_exit 2 $?
run questions answer api a1 "rotate now" --via console
check_exit 0 $?
is "$(field "$API" a1 .answered_via)" "console" "--via is recorded"

printf '\n(3) accept\n'
run questions accept site q4
check_exit 1 $?
says "no default"
run questions accept site --except q5
check_exit 0 $?
says "accepted site/q2"
says "site/q4 has no default"
is "$(field "$SITE" q2 .resolution)" "accepted" "q2 accepted"
is "$(field "$SITE" q2 .answer)" "blue" "the default became the answer"
is "$(field "$SITE" q5 .resolution)" "null" "--except left q5 open"
is "$(field "$SITE" q3 .resolution)" "null" "the applied q3 is untouched"
run questions accept api a2
check_exit 0 $?
is "$(field "$API" a2 .answer)" "yes" "accept by id"

printf '\n(4) park, unpark, drop\n'
run questions list --json site
is "$(ids_of)" "site/q4,site/q5" "q4 and q5 are still waiting"
run questions park site q5
check_exit 0 $?
is "$(field "$SITE" q5 .resolution)" "parked" "parked"
is "$(field "$SITE" q5 .answer)" "null" "park sets no answer"
run questions list --json site
is "$(ids_of)" "site/q4" "a parked question leaves the list"
run questions list --json site --parked
is "$(ids_of)" "site/q5" "--parked lists it"
page "$SITE" | grep -qF "parked" && ok "the page badges it parked" || bad "no parked badge on the page"
run questions park site q5
check_exit 1 $?
says "already parked"
run questions unpark site
check_exit 0 $?
says "unparked site/q5"
is "$(field "$SITE" q5 .resolution)" "null" "unpark clears the resolution"
is "$(field "$SITE" q5 .answered_at)" "null" "and its time"
run questions unpark site q5
check_exit 1 $?
says "not parked"
run questions park site q4 q5
check_exit 0 $?
run questions drop site q4
check_exit 0 $?
says "dropped site/q4"
is "$(field "$SITE" q4 .resolution)" "dropped" "a parked question can be dropped"
is "$(field "$SITE" q4 .answer)" "null" "drop sets no answer"
run questions drop site
check_exit 0 $?
says "dropped site/q5"
run questions drop site
says "nothing to drop"
run questions list --json site
is "$(ids_of)" "" "nothing waits in site"

printf '\n(5) reopen\n'
run questions reopen site q1
check_exit 0 $?
is "$(field "$SITE" q1 .resolution)" "null" "the resolution is gone"
is "$(field "$SITE" q1 .answer)" "null" "and the answer"
is "$(field "$SITE" q1 .answered_via)" "null" "and who"
page "$SITE" | grep -qF "Ship it?" && ok "q1 is back on the page" || bad "q1 not back on the page"
run questions reopen site q1
check_exit 1 $?
says "still open"
run questions reopen site q2
check_exit 0 $?
is "$(field "$SITE" q2 .answer)" "null" "reopening an accepted question clears the default it took"
run questions answer site q1 "yes"
run questions inbox site --ack q1
check_exit 0 $?
says "acknowledged site/q1"
run questions reopen site q1
check_exit 1 $?
says "tell that session"
is "$(field "$SITE" q1 .resolution)" "answered" "refused: still answered"

printf '\n(6) inbox\n'
run questions accept site q2
run questions inbox site --json
check_exit 0 $?
is "$(jq -r '[.[] | .id + ":" + .resolution] | sort | join(",")' "$OUT")" "q2:accepted,q4:dropped,q5:dropped" "answered, accepted and dropped, not the acknowledged q1"
is "$(jq -r '.[] | select(.id == "q2") | .answer' "$OUT")" "blue" "the answer is in the inbox"
run questions inbox site
says "dropped: do not do it"
says "answer: blue"
run questions inbox --json
is "$(ids_of)" "api/a1,api/a2,site/q2,site/q4,site/q5" "with no brain, every brain's"
run questions inbox api --json
is "$(ids_of)" "api/a1,api/a2" "api's two"
run questions inbox --ack q2
check_exit 2 $?
run questions inbox site --ack ghost
check_exit 5 $?
run questions inbox site --ack
check_exit 0 $?
run questions inbox site --json
is "$(cat "$OUT" | jq -r 'length')" "0" "--ack with no ids acknowledged them all"
field "$SITE" q2 .acked_at | grep -Eq '^20' && ok "acked_at is a time" || bad "acked_at: $(field "$SITE" q2 .acked_at)"
(cd "$API" && questions inbox . --hook > "$OUT" 2>&1)
check_exit 0 $?
says "you resolved 2 of this brain's questions"
(cd "$SITE" && questions inbox . --hook > "$OUT" 2>&1)
check_exit 0 $?
is "$(cat "$OUT")" "" "--hook prints nothing when everything is acknowledged"
(cd "$WORK/p/stray" && questions inbox . --hook > "$OUT" 2>&1)
check_exit 0 $?
is "$(cat "$OUT")" "" "--hook prints nothing and exits 0 outside any brain"

printf '\n(7) what a write leaves alone\n'
is "$(jq -r '.x_note' "$S")" "keep me" "an unknown top-level key survived every write"
is "$(jq -c '.questions[0].extra' "$S")" '{"a":1}' "so did an unknown key on a question"
leftovers="$(find "$SITE/.dashboard" -name '.state.json.*' | wc -l | tr -d ' ')"
is "$leftovers" "0" "no temp file left behind"
dashboard --dir "$SITE" check > "$OUT" 2>&1
check_exit 0 $?
is "$(jq -r '.updated' "$S")" "$(field "$SITE" q2 .acked_at)" "updated moved with the last write"
# a render that fails is a warning, and the write stays
mkdir -p "$WORK/badprod/bin"
printf '#!/bin/sh\nexit 1\n' > "$WORK/badprod/bin/dashboard"
chmod +x "$WORK/badprod/bin/dashboard"
run env CC_PRODUCT="$WORK/badprod" questions answer api a1 "second try"
check_exit 1 $?
says "already answered"
dsh "$API" question a3 "Third?" --hold --default "d"
run env CC_PRODUCT="$WORK/badprod" questions answer api a3 "fine"
check_exit 0 $?
says "warning: the change is saved but api's page was not redrawn"
is "$(field "$API" a3 .answer)" "fine" "the answer was written anyway"
# a state.json that is not valid is refused, not rewritten
mkdir -p "$WORK/p/broken/.dashboard"
echo "# broken" > "$WORK/p/broken/CLAUDE.md"
echo "{" > "$WORK/p/broken/.dashboard/state.json"
brains add "$WORK/p/broken" > /dev/null
run questions answer broken x "y"
check_exit 1 $?
says "broken"
is "$(cat "$WORK/p/broken/.dashboard/state.json")" "{" "the broken file is untouched"
run questions list
check_exit 0 $?
says "broken"
brains remove broken > /dev/null

printf '\n(8) dashboard follows the same rule\n'
dsh "$SITE" question q9 "Via dashboard?" --default "d" --hold
dsh "$SITE" question q9 --answer "yes"
run questions list --json site
is "$(ids_of)" "" "a question answered through dashboard is no longer waiting"
page "$SITE" | grep -qF "Via dashboard?" && bad "q9 still on the page" || ok "nor on the page"
run questions reopen site q9
check_exit 1 $?
says "on the dashboard"
dsh "$SITE" question p1 "Parked one" --default "d" --hold
dsh "$SITE" question p2 "Open one" --default "d" --hold
run questions park site p1
run dashboard --dir "$SITE" init "Next task" --replace
check_exit 0 $?
says "carried 3 open question(s)"
is "$(jq -r '[.questions[].id] | sort | join(",")' "$S")" "p1,p2,q3" "open, parked and applied carried over; answered, accepted and dropped archived"
is "$(field "$SITE" p1 .resolution)" "parked" "a carried question keeps its resolution"
run dashboard --dir "$SITE" show
says "? p1 (parked)"

printf '\n(9) usage\n'
run questions
check_exit 2 $?
run questions answer site p2
check_exit 2 $?
run questions answer ghost p2 "x"
check_exit 5 $?
run questions accept ghost
check_exit 5 $?
run questions reopen site nope
check_exit 5 $?
run questions --help
check_exit 0 $?
says "Exit codes"

printf '\n(10) the SessionStart hook\n'
# A minimal product (questions, dashboard and the libs), a throwaway HOME and an instance that is a git
# repo, so the hook runs end to end without secrets, vault or docs-build.
PROD="$WORK/prod"
mkdir -p "$PROD/bin" "$PROD/lib"
cp "$ROOT/bin/questions" "$ROOT/bin/dashboard" "$PROD/bin/"
cp "$ROOT"/lib/*.py "$PROD/lib/"
cp -R "$ROOT/lib/dashboard" "$PROD/lib/"
git init -q "$CC_HOME" 2> /dev/null
UVC="${UV_CACHE_DIR:-$HOME/.cache/uv}"
hook() { (cd "$1" && env HOME="$WORK/home" UV_CACHE_DIR="$UVC" CC_PRODUCT="${2:-$PROD}" bash "$ROOT/claude/hooks/session-start.sh" > "$OUT" 2>&1); }
mkdir -p "$WORK/home"
run questions inbox api --ack
hook "$API"
check_exit 0 $?
lacks "questions:"
run questions accept site p2
run questions inbox site --json
is "$(ids_of)" "site/p2" "p2 is waiting for its session"
hook "$SITE"
check_exit 0 $?
says "questions: you resolved 1 of this brain's questions"
says "questions inbox ."
run questions inbox site --ack
hook "$SITE"
lacks "questions:"
hook "$WORK/p/stray"
lacks "questions:"
mkdir -p "$WORK/noq/bin"
hook "$SITE" "$WORK/noq"
check_exit 0 $?
lacks "questions:"
dsh "$SITE" question p3 "More?" --default "d" --hold
run questions drop site p3
hook "$SITE"
says "you resolved 1"
is "$(grep -c '^questions:' "$OUT")" "1" "one line, however many"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
