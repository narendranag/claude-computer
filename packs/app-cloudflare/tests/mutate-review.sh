#!/usr/bin/env bash
# packs/app-cloudflare/tests/mutate-review.sh — templates/scripts/mutate-review.sh, the mutation review of the changed
# lines in a project's core paths, in throwaway git repos laid out like a scaffold.
#
# Usage: ./packs/app-cloudflare/tests/mutate-review.sh
#
# Offline: `pnpm` is a stub. `pnpm exec stryker --version` answers (or fails, with NO_STRYKER=1); `pnpm exec stryker run`
# logs its arguments and its folder to $PNPM_LOG and copies the canned report $CANNED to reports/mutation/mutation.json,
# the way Stryker's JSON reporter would. With SPAWN=N it also starts N `workerd` (a link to sleep) in .stryker-tmp/ and a
# child, writes their pids to $PIDS and stays up for $STAY seconds. `gh` (MUTATE_GH) prints $TOPICS; `sysctl` prints
# $FAKE_MEM and $FAKE_PRESSURE; `pgrep -P 1` prints $FAKE_ORPHANS lines (other calls go to the real pgrep). No real
# mutation run, no real workerd.
# Cases: (1) --help, usage, no base to compare with · (2) nothing to do: no CORE_PATHS, no core path changed, only
# deleted lines · (3) the ranges: git diff -U0 against the merge-base with origin/main, against a given base, committed and
# uncommitted lines, tests and .d.ts left out, --incremental and --concurrency 4 · (4) the report: each survivor as
# `file:line mutator original → replacement` with its covering tests, uncovered code listed apart, a clean run · (5) a
# NoCoverage on a line other mutants covered is a fault in the run, not a gap · (6) Stryker missing, no config, no report
# · (7) the stage and its policy: STAGE=, the topic, pilot by default, MUTATE_AT_<STAGE>, --anyway, --full and
# --ignoreStatic, unknown stage or policy · (8) the machine: the lock, concurrency from memory, orphaned workerd, memory
# pressure, the test-support warning · (9) the run's processes: the watchdog, TERM, workerd left behind, a dev server
#
# Exit codes: 0 every case passed · 1 a case failed
# SC2015: `ok` and `bad` never fail.
# shellcheck disable=SC2015
set -uo pipefail

cd "$(dirname "$0")/../../.." || exit 1
ROOT_DIR="$PWD"
SCRIPT="$ROOT_DIR/packs/app-cloudflare/templates/scripts/mutate-review.sh"
[ -x "$SCRIPT" ] || { echo "mutate-review.sh: $SCRIPT is missing or not executable" >&2; exit 1; }
command -v node > /dev/null || { echo "node is required (the script reads Stryker's report with it)" >&2; exit 1; }

W="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-mutate-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$W"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
has_line() { if grep -qxF -- "$2" "$1"; then ok "$3"; else bad "$3: no line '$2' in $(tr '\n' '|' < "$1")"; fi; }
has_text() { if grep -qF -- "$2" "$1"; then ok "$3"; else bad "$3: no '$2' in $(tr '\n' '|' < "$1")"; fi; }
lacks_text() { if grep -qF -- "$2" "$1"; then bad "$3: '$2' is in $(tr '\n' '|' < "$1")"; else ok "$3"; fi; }

mkdir -p "$W/bin"
cat > "$W/bin/pnpm" <<'EOF2'
#!/bin/sh
[ "$1" = exec ] && [ "$2" = stryker ] || exit 0
shift 2
case "$1" in
  --version) [ -z "${NO_STRYKER:-}" ] || exit 1; echo "10.1.1" ;;
  run)
    echo "cwd=$(pwd) $*" >> "$PNPM_LOG"
    if [ -n "${CANNED:-}" ]; then mkdir -p reports/mutation; cp "$CANNED" reports/mutation/mutation.json; fi
    if [ -n "${SPAWN:-}" ]; then pnpm-spawn; sleep "${STAY:-0}"; fi
    exit "${STRYKER_EXIT:-0}" ;;
esac
EOF2
chmod +x "$W/bin/pnpm"
cat > "$W/bin/pnpm-spawn" <<'EOF2'
#!/bin/sh
# Started by the pnpm stub as `pnpm-spawn`: N workerd in .stryker-tmp/, a child, their pids in $PIDS.
mkdir -p .stryker-tmp/sandbox-1
i=0
while [ "$i" -lt "$SPAWN" ]; do (cd .stryker-tmp/sandbox-1 && exec workerd 300) & echo $! >> "$PIDS"; i=$((i + 1)); done
sleep 300 & echo $! >> "$PIDS"
echo ready >> "$PIDS.ready"
EOF2
chmod +x "$W/bin/pnpm-spawn"
mkdir -p "$W/fake"
ln -s "$(command -v sleep)" "$W/fake/workerd"
# A multi-call coreutils (one binary, the tool chosen by its name) refuses to run as `workerd`: use a script, which the
# Linux kernel names after its file as well (macOS would not, but its sleep runs under any name).
if ! "$W/fake/workerd" 0 2> /dev/null; then
  rm "$W/fake/workerd"
  # shellcheck disable=SC2016 # $1 is for the script
  printf '#!/bin/sh\nsleep "$1"\n' > "$W/fake/workerd"
  chmod +x "$W/fake/workerd"
fi
cat > "$W/bin/gh" <<'EOF2'
#!/bin/sh
[ -n "${TOPICS:-}" ] && printf '%s\n' $TOPICS
exit 0
EOF2
cat > "$W/bin/sysctl" <<'EOF2'
#!/bin/sh
case "$*" in
  *hw.memsize*) echo "${FAKE_MEM:-17179869184}" ;;
  *memorystatus_vm_pressure_level*) echo "${FAKE_PRESSURE:-1}" ;;
  *) exit 1 ;;
esac
EOF2
REAL_PGREP="$(command -v pgrep)"
cat > "$W/bin/pgrep" <<EOF2
#!/bin/sh
case "\$*" in
  *"-P 1"*) i=0; while [ "\$i" -lt "\${FAKE_ORPHANS:-0}" ]; do echo \$((90000 + i)); i=\$((i + 1)); done ;;
  *) exec "$REAL_PGREP" "\$@" ;;
esac
EOF2
chmod +x "$W/bin/gh" "$W/bin/sysctl" "$W/bin/pgrep"

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export PNPM_LOG="$W/pnpm.log" CC_STATE="$W/state" MUTATE_GH="$W/bin/gh" PIDS="$W/pids"
unset STAGE MUTATE_CONCURRENCY MUTATE_MAX_WORKERD

# Canned Stryker JSON reports. src/lib/auth.ts line 2 is `  if (a === b && a !== "") {`; columns are 1-based, the end exclusive.
SRC='export function check(a: string, b: string) {\n  if (a === b && a !== \"\") {\n    return true;\n  }\n  return false;\n}'
report() { # report FILE MUTANTS-JSON: auth.ts with the given mutants, two tests
  printf '{"schemaVersion":"2","thresholds":{"high":80,"low":60},"testFiles":{"test/auth.test.ts":{"tests":[{"id":"t1","name":"rejects a wrong key"},{"id":"t2","name":"accepts the right key"}]}},"files":{"src/lib/auth.ts":{"language":"typescript","source":"%s","mutants":[%s]}}}\n' "$SRC" "$2" > "$1"
}
EQ='{"id":"1","mutatorName":"EqualityOperator","replacement":"a !== b","location":{"start":{"line":2,"column":7},"end":{"line":2,"column":14}},"status":"Survived","coveredBy":["t1","t2"]}'
KILLED='{"id":"2","mutatorName":"LogicalOperator","replacement":"a === b || a !== \"\"","location":{"start":{"line":2,"column":7},"end":{"line":2,"column":26}},"status":"Killed","coveredBy":["t1"],"killedBy":["t1"]}'
LONELY='{"id":"3","mutatorName":"BooleanLiteral","replacement":"false","location":{"start":{"line":3,"column":12},"end":{"line":3,"column":16}},"status":"NoCoverage"}'
LOST='{"id":"4","mutatorName":"StringLiteral","replacement":"\"Stryker was here!\"","location":{"start":{"line":2,"column":24},"end":{"line":2,"column":26}},"status":"NoCoverage"}'
report "$W/survivor.json" "$EQ,$KILLED"
report "$W/clean.json" "$KILLED"
report "$W/uncovered.json" "$KILLED,$LONELY"
report "$W/lost.json" "$KILLED,$LOST"

R=""
n=0
# A repo laid out like a scaffold: the script, ci-lib.sh and the config the way new-app writes them, Stryker's config, some
# code and tests; origin/main is the base commit, and the work is on a branch.
fresh() {
  n=$((n + 1)); R="$W/r$n"
  mkdir -p "$R/scripts" "$R/.github/ci" "$R/src/lib" "$R/src/core" "$R/test"
  cp "$SCRIPT" "$R/scripts/mutate-review.sh"
  cp "$ROOT_DIR/lib/ci/ci-lib.sh" "$R/.github/ci/ci-lib.sh"
  printf "CC_CI=1\nCI_SKIP='*.md docs/*'\nCI_KEEP='src/* test/*'\nCORE_PATHS='src/lib/auth.ts src/lib/keys.ts src/core/*'\n" > "$R/.github/ci/config"
  echo '{}' > "$R/stryker.config.json"
  echo 'export default {};' > "$R/vitest.mutate.config.ts"
  printf 'export function check(a: string, b: string) {\n  if (a === b) {\n    return true;\n  }\n  return false;\n}\nexport const LIMIT = 5;\nexport function limit(n: number) {\n  return n > LIMIT;\n}\n' > "$R/src/lib/auth.ts"
  printf 'export const x = 1;\n' > "$R/src/util.ts"
  printf 'export const gate = 1;\n' > "$R/src/core/gate.ts"
  printf 'export const gate = 1;\n' > "$R/src/core/gate.test.ts"
  printf 'export const t: number = 1;\n' > "$R/src/core/types.d.ts"
  printf 'node_modules/\nreports/\n.stryker-tmp/\n' > "$R/.gitignore"
  git -C "$R" init -q -b main && git -C "$R" add -A && git -C "$R" commit -q -m base
  git -C "$R" update-ref refs/remotes/origin/main HEAD
  git -C "$R" checkout -q -b work
  : > "$PNPM_LOG"
  rm -f "$PIDS" "$PIDS.ready"
  rm -rf "$CC_STATE"
  unset NO_STRYKER CANNED STRYKER_EXIT TOPICS FAKE_MEM FAKE_PRESSURE FAKE_ORPHANS SPAWN STAY
}
# The work: auth.ts changes line 2 and line 9 and gains lines 11-12; keys.ts is new (3 lines); gate.ts changes line 1;
# a test, a .d.ts and a file outside the core paths change too.
work() {
  printf 'export function check(a: string, b: string) {\n  if (a === b && a !== "") {\n    return true;\n  }\n  return false;\n}\nexport const LIMIT = 5;\nexport function limit(n: number) {\n  return n >= LIMIT;\n}\nexport const A = 1;\nexport const B = 2;\n' > "$R/src/lib/auth.ts"
  printf 'export function key(k: string) {\n  return k.length > 8;\n}\n' > "$R/src/lib/keys.ts"
  printf 'export const gate = 2;\n' > "$R/src/core/gate.ts"
  printf 'export const gate = 2;\n' > "$R/src/core/gate.test.ts"
  printf 'export const t: number = 2;\n' > "$R/src/core/types.d.ts"
  printf 'export const x = 2;\n' > "$R/src/util.ts"
  git -C "$R" add -A && git -C "$R" commit -q -m work
}
# run [args…]: exit code of the script in $R; stdout in $W/out, stderr in $W/err.
run() { (cd "$R" && PATH="$W/bin:$W/fake:$PATH" scripts/mutate-review.sh "$@" > "$W/out" 2> "$W/err"); }
# alive PID…: how many of the pids are still running.
alive() { local p n=0; for p in "$@"; do kill -0 "$p" 2> /dev/null && n=$((n + 1)); done; echo "$n"; }
# wait_for FILE: up to 10 s for it to appear.
wait_for() { local i=0; while [ ! -f "$1" ] && [ "$i" -lt 50 ]; do sleep 0.2; i=$((i + 1)); done; }
all() { cat "$W/out" "$W/err"; }
calls() { grep -c '^cwd=' "$PNPM_LOG" || true; }

echo "(1) --help, usage, no base"
fresh; run --help; rc=$?
is "$rc" "0" "--help exits 0"
has_text "$W/out" "Usage: scripts/mutate-review.sh [--full] [--anyway] [BASE]" "--help prints the usage"
has_text "$W/out" "CORE_PATHS" "--help names CORE_PATHS"
run --nonsense; rc=$?
is "$rc" "2" "an unknown option exits 2"
run a b; rc=$?
is "$rc" "2" "two arguments exit 2"
fresh; work; git -C "$R" update-ref -d refs/remotes/origin/main; run; rc=$?
is "$rc" "2" "no origin/main and no BASE: exit 2"
has_text "$W/err" "no origin/main to take the merge-base with: pass BASE" "and it says to pass BASE"
fresh; work; run nonesuch; rc=$?
is "$rc" "2" "a BASE that is not a commit: exit 2"
has_text "$W/err" "nonesuch is not a commit" "and it names it"

echo "(2) nothing to do"
fresh; work; printf "CC_CI=1\nCORE_PATHS=''\n" > "$R/.github/ci/config"; run; rc=$?
is "$rc" "0" "no CORE_PATHS: exit 0"
has_text "$W/out" "no CORE_PATHS in .github/ci/config: nothing to review" "and it says so"
is "$(calls)" "0" "and Stryker did not run"
fresh; printf 'export const x = 2;\n' > "$R/src/util.ts"; printf 'changed\n' >> "$R/README.md"; git -C "$R" add -A; git -C "$R" commit -q -m "no core"; run; rc=$?
is "$rc" "0" "a change outside the core paths: exit 0"
has_text "$W/out" "no core paths changed since" "and it says so"
is "$(calls)" "0" "and Stryker did not run"
fresh; printf 'export function check(a: string, b: string) {\n  if (a === b) {\n    return true;\n  }\n}\nexport const LIMIT = 5;\nexport function limit(n: number) {\n  return n > LIMIT;\n}\n' > "$R/src/lib/auth.ts"
git -C "$R" add -A; git -C "$R" commit -q -m "delete lines"; run; rc=$?
is "$rc" "0" "a core change that only deletes lines: exit 0"
has_text "$W/out" "only delete lines: nothing to mutate" "and it says so"
is "$(calls)" "0" "and Stryker did not run"
fresh; work; (cd "$R" && PATH="$W/bin:$PATH" CORE_PATHS='' scripts/mutate-review.sh > "$W/out" 2> "$W/err"); rc=$?
is "$rc" "0" "CORE_PATHS set empty in the environment beats the file: exit 0"
is "$(calls)" "0" "and Stryker did not run"

echo "(3) the ranges"
fresh; work; CANNED="$W/clean.json" run; rc=$?
is "$rc" "0" "a core change with every mutant killed: exit 0"
is "$(calls)" "1" "Stryker ran once"
args="$(sed 's/^cwd=[^ ]* //' "$PNPM_LOG")"
want="run --mutate src/core/gate.ts:1-1,src/lib/auth.ts:2-2,src/lib/auth.ts:9-9,src/lib/auth.ts:11-12,src/lib/keys.ts:1-3"
case "$args" in "$want"*) ok "--mutate has the changed ranges of the core files only, in path order" ;; *) bad "--mutate: want '$want ...', got '$args'" ;; esac
case "$args" in *" --incremental"*) ok "with --incremental" ;; *) bad "no --incremental in '$args'" ;; esac
case "$args" in *" --concurrency 1 "*) ok "--concurrency 1 on a 16 GB machine" ;; *) bad "no --concurrency 1 in '$args'" ;; esac
case "$args" in *" --ignoreStatic"*) ok "and --ignoreStatic without --full" ;; *) bad "no --ignoreStatic in '$args'" ;; esac
[ ! -d "$CC_STATE/mutate.lock" ] && ok "the lock is gone after the run" || bad "the lock is still there after the run"
is "$(sed 's/^cwd=\([^ ]*\) .*/\1/' "$PNPM_LOG")" "$R" "in the project's folder"
has_text "$W/err" "mutating 5 range(s) in 3 file(s)" "it says what it mutates"
has_text "$W/err" "stage pilot (no stage yet, so pilot" "with no stage it runs as pilot"
# a given base, and lines that are not committed yet
fresh; work; printf 'export function check(a: string, b: string) {\n  if (a === b && a !== "") {\n    return true;\n  }\n  return false;\n}\nexport const LIMIT = 5;\nexport function limit(n: number) {\n  return n >= LIMIT;\n}\nexport const A = 1;\nexport const B = 2;\nexport const C = 3;\n' > "$R/src/lib/auth.ts"
CANNED="$W/clean.json" run HEAD; rc=$?
args="$(sed 's/^cwd=[^ ]* //' "$PNPM_LOG")"
case "$args" in "run --mutate src/lib/auth.ts:13-13 "*) ok "BASE=HEAD: only the line not committed yet (the working tree is compared)" ;; *) bad "BASE=HEAD: want 'run --mutate src/lib/auth.ts:13-13', got '$args'" ;; esac
: > "$PNPM_LOG"; first="$(git -C "$R" rev-list --max-parents=0 HEAD)"
CANNED="$W/clean.json" run "$first"
args="$(sed 's/^cwd=[^ ]* //' "$PNPM_LOG")"
case "$args" in "run --mutate src/core/gate.ts:1-1,src/lib/auth.ts:2-2,src/lib/auth.ts:9-9,src/lib/auth.ts:11-13,src/lib/keys.ts:1-3 "*) ok "BASE=<the first commit>: committed and uncommitted lines together" ;; *) bad "BASE=<first>: got '$args'" ;; esac

echo "(4) the report"
fresh; work; CANNED="$W/survivor.json" run; rc=$?
is "$rc" "1" "a survivor: exit 1"
has_line "$W/out" "src/lib/auth.ts:2 EqualityOperator a === b → a !== b" "the survivor is file:line mutator original → replacement"
has_line "$W/out" "    covered by: rejects a wrong key; accepts the right key" "with the tests that cover it"
has_line "$W/out" "mutate-review: 2 mutants: 1 killed, 0 timed out, 1 survived, 0 not covered" "and a count"
lacks_text "$W/out" "not covered (" "no uncovered heading when nothing is uncovered"
fresh; work; CANNED="$W/uncovered.json" run; rc=$?
is "$rc" "1" "uncovered code: exit 1"
has_text "$W/out" "not covered (no test reaches this code" "uncovered code has a heading of its own"
has_line "$W/out" "src/lib/auth.ts:3 BooleanLiteral true → false" "and is listed as file:line mutator original → replacement"
lacks_text "$W/out" "survived (" "and is not a survivor"
lacks_text "$W/err" "fault" "and is not a fault in the run"
has_line "$W/out" "mutate-review: 2 mutants: 1 killed, 0 timed out, 0 survived, 1 not covered" "with its count"
fresh; work; CANNED="$W/clean.json" run; rc=$?
is "$rc" "0" "every mutant killed: exit 0"
has_line "$W/out" "mutate-review: 1 mutant: 1 killed, 0 timed out, 0 survived, 0 not covered" "and a count"

echo "(5) NoCoverage that is a fault in the run"
fresh; work; CANNED="$W/lost.json" run; rc=$?
is "$rc" "1" "a NoCoverage on a line other mutants covered: exit 1"
has_text "$W/err" "mutate-review: the run lost coverage: 1 mutant is NoCoverage on a line that other mutants covered (src/lib/auth.ts:2)" "it is a fault in the run, naming the line"
has_text "$W/err" "isolate: true" "and says where to look"
lacks_text "$W/out" "not covered (" "it is not listed as a gap in the tests"

echo "(6) Stryker missing, no config, no report"
fresh; work; NO_STRYKER=1 CANNED="$W/clean.json" run; rc=$?
is "$rc" "3" "Stryker not installed: exit 3"
has_text "$W/err" "pnpm add -D @stryker-mutator/core @stryker-mutator/vitest-runner" "and the command to install it"
is "$(calls)" "0" "and it did not run"
fresh; work; rm "$R/stryker.config.json"; git -C "$R" add -A; git -C "$R" commit -q -m "no stryker config"; CANNED="$W/clean.json" run; rc=$?
is "$rc" "5" "no stryker.config.json: exit 5"
has_text "$W/err" "stryker.config.json" "and it names the file"
fresh; work; rm "$R/vitest.mutate.config.ts"; git -C "$R" add -A; git -C "$R" commit -q -m "no vitest.mutate.config.ts"; CANNED="$W/clean.json" run; rc=$?
is "$rc" "5" "no vitest.mutate.config.ts: exit 5"
has_text "$W/err" "vitest.mutate.config.ts" "and it names the file"
fresh; work; run; rc=$?
is "$rc" "1" "Stryker wrote no report: exit 1"
has_text "$W/err" "wrote no reports/mutation/mutation.json: the run failed" "and it says the run failed"
fresh; work; rm -rf "$R/reports"; mkdir -p "$R/reports/mutation"; cp "$W/survivor.json" "$R/reports/mutation/mutation.json"; run; rc=$?
is "$rc" "1" "an old report is not read as this run's"
has_text "$W/err" "wrote no reports/mutation/mutation.json: the run failed" "it says the run failed, since the old report was removed first"
lacks_text "$W/out" "EqualityOperator" "and its survivors are not printed"

echo "(7) the stage and its policy"
for st in prototype internal hobby; do
  fresh; work; printf 'STAGE=%s\n' "$st" >> "$R/.github/ci/config"; CANNED="$W/survivor.json" run; rc=$?
  is "$rc" "0" "STAGE=$st: exit 0"
  has_text "$W/out" "stage $st (STAGE in .github/ci/config): mutation review is off" "STAGE=$st: it says the review is off"
  is "$(calls)" "0" "STAGE=$st: Stryker did not run"
done
fresh; work; TOPICS="good-first stage-internal" CANNED="$W/survivor.json" run; rc=$?
is "$rc" "0" "the topic stage-internal: off, exit 0"
has_text "$W/out" "stage internal (the GitHub topic stage-internal): mutation review is off" "and it names the topic"
fresh; work; TOPICS="stage-pilot" CANNED="$W/survivor.json" run; rc=$?
is "$rc" "1" "the topic stage-pilot: core, a survivor blocks"
fresh; work; printf 'STAGE=pilot\n' >> "$R/.github/ci/config"; TOPICS="stage-prototype" CANNED="$W/survivor.json" run; rc=$?
is "$rc" "1" "STAGE= in the config wins over the topic"
fresh; work; TOPICS="stage-internal" CANNED="$W/survivor.json" run --anyway; rc=$?
is "$rc" "0" "--anyway at an off stage: advisory, a survivor does not block"
is "$(calls)" "1" "and Stryker ran"
has_text "$W/out" "advisory at this stage" "and it says the survivors do not block"
has_line "$W/out" "src/lib/auth.ts:2 EqualityOperator a === b → a !== b" "the survivor is still printed"
fresh; work; TOPICS="stage-internal" CANNED="$W/lost.json" run --anyway; rc=$?
is "$rc" "1" "advisory still fails a run that lost coverage"
fresh; work; printf 'MUTATE_AT_PILOT=advisory\n' >> "$R/.github/ci/config"; CANNED="$W/survivor.json" run; rc=$?
is "$rc" "0" "MUTATE_AT_PILOT=advisory: a survivor does not block"
fresh; work; printf 'STAGE=hobby\nMUTATE_AT_HOBBY=core\n' >> "$R/.github/ci/config"; CANNED="$W/survivor.json" run; rc=$?
is "$rc" "1" "MUTATE_AT_HOBBY=core: a hobby repo is reviewed and a survivor blocks"
fresh; work; printf 'MUTATE_AT_PILOT=off\n' >> "$R/.github/ci/config"; CANNED="$W/survivor.json" run; rc=$?
is "$rc" "0" "MUTATE_AT_PILOT=off: exit 0"
is "$(calls)" "0" "and Stryker did not run"
fresh; work; printf 'STAGE=beta\n' >> "$R/.github/ci/config"; run; rc=$?
is "$rc" "5" "an unknown stage: exit 5"
has_text "$W/err" "unknown stage 'beta'" "and it names it"
fresh; work; printf 'MUTATE_AT_PILOT=sometimes\n' >> "$R/.github/ci/config"; run; rc=$?
is "$rc" "5" "an unknown policy: exit 5"
has_text "$W/err" "MUTATE_AT_PILOT must be off, advisory or core" "and it says what it may be"
fresh; work; TOPICS="stage-production" CANNED="$W/clean.json" run; rc=$?
is "$rc" "0" "production, every mutant killed: exit 0"
has_text "$W/err" "production: run with --full before a release" "production without --full: the reminder"
fresh; work; TOPICS="stage-production" CANNED="$W/clean.json" run --full; rc=$?
lacks_text "$PNPM_LOG" "--ignoreStatic" "--full: whole-suite mutants are not skipped"
lacks_text "$W/err" "run with --full" "and no reminder"
has_text "$W/err" "whole-suite mutants included" "and it says so"
fresh; work; CANNED="$W/clean.json" run --full --full; rc=$?
is "$rc" "0" "a flag given twice is harmless"
fresh; work; run --full a b; rc=$?
is "$rc" "2" "--full with two bases: exit 2"

echo "(8) the machine"
fresh; work; mkdir -p "$CC_STATE/mutate.lock"; sleep 30 & holder=$!; echo "$holder" > "$CC_STATE/mutate.lock/pid"; echo /elsewhere > "$CC_STATE/mutate.lock/where"
CANNED="$W/clean.json" run; rc=$?
is "$rc" "1" "another live run holds the lock: exit 1"
has_text "$W/err" "another mutation run is using this machine (pid $holder, in /elsewhere)" "and it names the run"
has_text "$W/err" "never kill it to start another" "and says to wait"
is "$(calls)" "0" "and Stryker did not run"
is "$(cat "$CC_STATE/mutate.lock/pid")" "$holder" "and the other run's lock is left alone"
kill "$holder" 2> /dev/null; wait "$holder" 2> /dev/null
CANNED="$W/clean.json" run; rc=$?
is "$rc" "0" "the holder is gone: its lock is taken over and the run goes ahead"
has_text "$W/err" "taking over the lock of a run that is gone (pid $holder)" "and it says so"
[ ! -d "$CC_STATE/mutate.lock" ] && ok "and the lock is removed at the end" || bad "the lock was left behind"
fresh; work; FAKE_ORPHANS=51 CANNED="$W/clean.json" run; rc=$?
is "$rc" "1" "51 orphaned workerd: exit 1"
has_text "$W/err" "51 orphaned workerd are running on this machine (more than 50)" "and it counts them"
is "$(calls)" "0" "and Stryker did not run"
[ ! -d "$CC_STATE/mutate.lock" ] && ok "and the lock is released" || bad "the lock was left behind after a refusal"
fresh; work; FAKE_ORPHANS=50 CANNED="$W/clean.json" run; rc=$?
is "$rc" "0" "50 orphaned workerd, the limit itself: the run goes ahead"
fresh; work; FAKE_ORPHANS=3 CANNED="$W/clean.json" MUTATE_MAX_WORKERD=2 run; rc=$?
is "$rc" "1" "MUTATE_MAX_WORKERD=2 and 3 orphans: exit 1"
fresh; work; FAKE_PRESSURE=4 CANNED="$W/clean.json" run; rc=$?
is "$rc" "1" "critical memory pressure: exit 1"
has_text "$W/err" "memory pressure is critical" "and it says so"
is "$(calls)" "0" "and Stryker did not run"
fresh; work; FAKE_PRESSURE=2 CANNED="$W/clean.json" run; rc=$?
is "$rc" "0" "memory pressure that is not critical: the run goes ahead"
for case in "51539607552 2" "137438953472 4" "8589934592 1" "25769803776 1"; do
  # shellcheck disable=SC2086 # two words on purpose
  set -- $case
  fresh; work; FAKE_MEM="$1" CANNED="$W/clean.json" run
  has_text "$PNPM_LOG" "--concurrency $2 " "$(($1 / 1073741824)) GB of memory: --concurrency $2"
done
fresh; work; MUTATE_CONCURRENCY=3 CANNED="$W/clean.json" run
has_text "$PNPM_LOG" "--concurrency 3 " "MUTATE_CONCURRENCY=3 wins over the memory"
for v in 0 two -1; do
  fresh; work; MUTATE_CONCURRENCY="$v" CANNED="$W/clean.json" run; rc=$?
  is "$rc" "2" "MUTATE_CONCURRENCY=$v: exit 2"
done
fresh; work; printf 'let shared;\nexport function localEnv() { shared ??= 1; }\n' > "$R/test/support.ts"; CANNED="$W/clean.json" run
has_text "$W/err" "warning: test/support.ts keeps a miniflare per module and never stops it" "a support file without disposeShared: a warning"
fresh; work; printf 'let shared;\nexport function localEnv() { shared ??= 1; }\nexport async function disposeShared() {}\n' > "$R/test/support.ts"; CANNED="$W/clean.json" run
lacks_text "$W/err" "warning:" "with disposeShared: no warning"

echo "(9) the run's processes"
fresh; work; SPAWN=3 STAY=60 MUTATE_MAX_WORKERD=2 run; rc=$?
is "$rc" "1" "3 workerd in this run past MUTATE_MAX_WORKERD=2: the watchdog stops it, exit 1"
has_text "$W/err" "3 workerd are running in this run (more than 2): stopping it" "and it says why"
has_text "$W/err" "disposeShared" "and what to add"
# shellcheck disable=SC2046 # one pid per line
is "$(alive $(cat "$PIDS"))" "0" "every workerd and the child are gone"
[ ! -d "$CC_STATE/mutate.lock" ] && ok "and the lock is released" || bad "the lock was left behind by the watchdog"
fresh; work; (cd "$R" && SPAWN=2 STAY=60 PATH="$W/bin:$W/fake:$PATH" exec scripts/mutate-review.sh > "$W/out" 2> "$W/err") & spid=$!
wait_for "$PIDS.ready"; sleep 0.5
kill -TERM "$spid"; wait "$spid"; rc=$?
is "$rc" "143" "TERM: the script ends with 143"
# shellcheck disable=SC2046
is "$(alive $(cat "$PIDS"))" "0" "and Stryker's child and its workerd are gone"
[ ! -d "$CC_STATE/mutate.lock" ] && ok "and the lock is released" || bad "the lock was left behind after TERM"
# A workerd outside Stryker's group left behind when it ends, and a dev server in the project's own folder.
fresh; work; (cd "$R" && exec "$W/fake/workerd" 300) & dev=$!
cat > "$W/bin/pnpm-spawn-orphan" <<'EOF2'
#!/usr/bin/env bash
# A workerd that escaped Stryker's process group (set -m: a group of its own), so only the .stryker-tmp sweep finds it.
mkdir -p .stryker-tmp/sandbox-2
set -m
(cd .stryker-tmp/sandbox-2 && exec workerd 300) > /dev/null 2>&1 & echo $! >> "$PIDS"
EOF2
chmod +x "$W/bin/pnpm-spawn-orphan"
cp "$W/bin/pnpm" "$W/bin/pnpm.real"
sed 's/pnpm-spawn; sleep/pnpm-spawn-orphan; sleep/' "$W/bin/pnpm.real" > "$W/bin/pnpm"
SPAWN=1 CANNED="$W/clean.json" run; rc=$?
mv "$W/bin/pnpm.real" "$W/bin/pnpm"
is "$rc" "0" "a clean run that left a workerd behind: exit 0"
has_text "$W/err" "stopping 1 workerd left in .stryker-tmp" "it stops the workerd left in .stryker-tmp"
# shellcheck disable=SC2046
is "$(alive $(cat "$PIDS"))" "0" "and it is gone"
is "$(alive "$dev")" "1" "a workerd in the project's own folder (a dev server) is left running"
fresh; work; SPAWN=0 CANNED="$W/clean.json" run; rc=$?
is "$rc" "0" "a clean run whose Stryker left a child running: exit 0"
# shellcheck disable=SC2046
is "$(alive $(cat "$PIDS"))" "0" "and the child left in Stryker's process group is stopped"
kill "$dev" 2> /dev/null; wait "$dev" 2> /dev/null

echo
printf '%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
