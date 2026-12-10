#!/usr/bin/env bash
# tests/heavy.sh — bin/heavy: heavy commands take turns per machine. Slots in a private state folder, memory pressure
# faked with HEAVY_FAKE_PRESSURE, so nothing touches the machine's real lock or reads its real memory.
#
# Cases: usage errors exit 2 · the command runs and its exit code passes through · a second run waits while the slot
# is held, says why, and runs after · a nested call (HEAVY_HELD) and a CI run never wait · memory pressure at warn
# holds a run until it is normal; warn with room runs at once; critical waits · a holder killed with -9 frees the
# slot at once (flock, no stale lock) · status names the holder, --json · --slots 2 lets two run at once
#
# Usage: ./tests/heavy.sh
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile.
# SC2015: `ok` and `bad` never fail. SC2016: the test command is single-quoted on purpose; it expands when it runs.
# shellcheck disable=SC2015,SC2016
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
. tests/home.sh
command -v uv > /dev/null || { echo "uv is required" >&2; exit 1; }
H="$PWD/bin/heavy"
W="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-heavy-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$W" "$CC_HOME"; jobs -p | xargs kill 2> /dev/null' EXIT
export CC_STATE="$W/state" HEAVY_POLL=0.1 HEAVY_SAY_EVERY=0.3 HEAVY_FAKE_PRESSURE="$W/pressure"
unset HEAVY_HELD HEAVY_SLOTS CI
echo 1 > "$W/pressure"

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
is()  { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
wait_for() { local i=0; while ! eval "$1" && [ "$i" -lt 100 ]; do sleep 0.1; i=$((i + 1)); done; eval "$1"; }
banner() { printf '\n%s\n' "== $1"; }
# A holder runs until its release file appears, so no case depends on how long a heavy (uv run) takes to start.
hold() { printf "touch '%s/%s.started'; while [ ! -e '%s/%s.go' ]; do sleep 0.05; done" "$W" "$1" "$W" "$1"; }
release() { touch "$W/$1.go"; }

banner "usage"
out="$("$H" --help 2>&1)"; rc=$?
is "$rc" 0 "--help exits 0"
case "$out" in *"Usage:"*"Exit codes:"*) ok "--help prints Usage and Exit codes" ;; *) bad "--help lacks Usage or Exit codes" ;; esac
"$H" > /dev/null 2>&1; is "$?" 2 "no arguments: exit 2"
"$H" -- > /dev/null 2>&1; is "$?" 2 "no command after --: exit 2"
"$H" sleep 1 > /dev/null 2>&1; is "$?" 2 "no --: exit 2"
"$H" --slots 0 -- true > /dev/null 2>&1; is "$?" 2 "--slots 0: exit 2"
"$H" --slots x -- true > /dev/null 2>&1; is "$?" 2 "--slots x: exit 2"
HEAVY_SLOTS=0 "$H" -- true > /dev/null 2>&1; is "$?" 2 "HEAVY_SLOTS=0: exit 2"
"$H" status --bogus > /dev/null 2>&1; is "$?" 2 "status --bogus: exit 2"

banner "runs, passes the exit code"
out="$("$H" -- sh -c 'echo inside; exit 3' 2> /dev/null)"; rc=$?
is "$rc" 3 "the command's exit code (3) passes through"
is "$out" inside "the command's output passes through"
"$H" -- /nonexistent/cmd > /dev/null 2>&1; is "$?" 3 "a missing command: exit 3"
out="$("$H" -- sh -c 'echo "held=$HEAVY_HELD"' 2> /dev/null)"
is "$out" "held=1" "the command runs with HEAVY_HELD=1"

banner "a second run waits for the first"
"$H" -- sh -c "$(hold a); touch '$W/a.done'" 2> /dev/null &
wait_for "[ -e '$W/a.started' ]" || bad "the first run never started"
"$H" -- sh -c "[ -e '$W/a.done' ] && touch '$W/b.after'" 2> "$W/b.err" &
bp=$!
wait_for "grep -q 'every slot busy' '$W/b.err'"
release a
wait "$bp"
if [ -e "$W/b.after" ]; then ok "the second run started only after the first finished"; else bad "the second run did not wait for the first"; fi
grep -q "waiting.*every slot busy: sh -c" "$W/b.err" && ok "the waiting run says what it waits for" || bad "no waiting line: $(cat "$W/b.err")"
wait

banner "nested and CI never wait"
"$H" -- sh -c "$(hold n)" 2> /dev/null &
wait_for "[ -e '$W/n.started' ]" || bad "the holder never started"
HEAVY_HELD=1 "$H" -- true 2> /dev/null && CI=1 "$H" -- true 2> /dev/null
[ ! -e "$W/n.go" ] && ok "HEAVY_HELD and CI run at once while the slot is held" || bad "a nested or CI run waited"
release n
wait
"$H" -- sh -c "'$H' -- true" 2> /dev/null && ok "a heavy run inside a heavy run doesn't deadlock" || bad "nested call failed"

banner "memory pressure"
echo 2 > "$W/pressure"
"$H" -- touch "$W/p.ran" 2> "$W/p.err" &
pid=$!
wait_for "grep -q 'waiting' '$W/p.err'"
[ ! -e "$W/p.ran" ] && ok "pressure at warn: the run waits" || bad "pressure at warn: it ran anyway"
grep -q "waiting.*memory pressure warn" "$W/p.err" && ok "the waiting run says memory pressure is at warn" || bad "no pressure line: $(cat "$W/p.err")"
echo 1 > "$W/pressure"
wait "$pid"
[ -e "$W/p.ran" ] && ok "pressure back to normal: the run goes ahead" || bad "the run never went ahead"
echo "2 50" > "$W/pressure"
start=$(date +%s)
"$H" -- true 2> /dev/null
[ $(( $(date +%s) - start )) -le 1 ] && ok "warn with 50 % free: the run goes at once" || bad "warn with 50 % free: it waited"
for c in "2 10" "4 60"; do
  echo "$c" > "$W/pressure"
  rm -f "$W/q.ran"
  "$H" -- touch "$W/q.ran" 2> "$W/q.err" &
  pid=$!
  wait_for "grep -q 'waiting' '$W/q.err'"
  [ ! -e "$W/q.ran" ] && ok "pressure '$c': the run waits" || bad "pressure '$c': it ran anyway"
  echo 1 > "$W/pressure"
  wait "$pid"
done
grep -q "critical" "$W/q.err" && ok "the critical wait says so" || bad "no critical line: $(cat "$W/q.err")"

banner "a holder killed with -9 frees the slot"
"$H" -- sleep 30 2> /dev/null &
hp=$!
wait_for "'$H' status | grep -q 'slot 0: sleep 30'" || bad "the sleep holder never showed"
kill -9 "$hp"; pkill -9 -f "^sleep 30$" 2> /dev/null; wait "$hp" 2> /dev/null
start=$(date +%s)
"$H" -- true 2> /dev/null
[ $(( $(date +%s) - start )) -le 1 ] && ok "a holder killed with -9 leaves no stale lock" || bad "the slot stayed taken after kill -9"

banner "status"
"$H" -- sleep 30 2> /dev/null &
hp=$!
wait_for "'$H' status --json | grep -q '\"free\": false'" && ok "status --json shows the held slot" || bad "status --json: $("$H" status --json)"
"$H" status --json > "$W/status.json"
grep -q '"pressure": "normal"' "$W/status.json" && ok "status --json shows memory pressure" || bad "status --json has no pressure"
is "$(python3 -c 'import json, sys; print(json.load(sys.stdin)["slots"][0]["cmd"])' < "$W/status.json" 2> /dev/null)" "['sleep', '30']" "status --json names the holder's command"
kill -TERM "$hp"; wait "$hp" 2> /dev/null
"$H" status | grep -q "slot 0: free" && ok "status shows a free slot once the holder is gone" || bad "slot not free: $("$H" status)"

banner "--slots 2"
"$H" --slots 2 -- sh -c "$(hold s1)" 2> /dev/null &
"$H" --slots 2 -- sh -c "$(hold s2)" 2> /dev/null &
wait_for "[ -e '$W/s1.started' ] && [ -e '$W/s2.started' ]" && ok "two runs go at once with two slots" || bad "the second slot was not used"
"$H" --slots 2 -- touch "$W/s3.ran" 2> "$W/s3.err" &
wait_for "grep -q 'every slot busy' '$W/s3.err'" && [ ! -e "$W/s3.ran" ] && ok "a third run waits" || bad "no wait for a third run: $(cat "$W/s3.err")"
release s1; release s2
wait

banner "a TERM to heavy stops the command and frees the slot"
"$H" -- sh -c "echo \$\$ > '$W/t.pid'; exec sleep 30" < /dev/null 2> /dev/null &
hp=$!
wait_for "[ -s '$W/t.pid' ]" || bad "the command never started"
cp="$(cat "$W/t.pid")"
kill -TERM "$hp"
wait "$hp"; rc=$?
is "$rc" 143 "heavy exits 128+TERM"
wait_for "! kill -0 $cp 2> /dev/null" && ok "the command is gone" || { bad "the command is still running"; kill "$cp" 2> /dev/null; }
out="$("$H" -- true 2>&1)"; rc=$?
is "$rc:$out" "0:" "the slot is free at once afterwards"

printf '\nheavy: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
