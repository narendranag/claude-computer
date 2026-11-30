#!/usr/bin/env bash
# packs/app-cloudflare/tests/test-budget.sh — templates/scripts/test-budget.mjs, the per-file time budgets every web,
# ssr and site scaffold carries (docs/TESTING.md, "Speed and reliability" 1), over canned vitest JSON and junit
# reports. No test runner runs.
#
# Usage: ./packs/app-cloudflare/tests/test-budget.sh
#
# Cases: (1) under budget: the five slowest files, nothing over, the run total · (2) a unit file over: printed without
# --enforce (exit 0), exit 1 with it · (3) an integration file over, and what counts as integration: the default globs,
# CI_INTEGRATION_GLOB, a project named integration in the report; an integration file that is fine as such is over as a
# unit file · (4) `budget: breadth` in a file's first lines: reported, never failing · (5) the run total: wall clock over
# 60 s fails, parallel files that add up to more do not · (6) overrides: .github/ci/config (CI_CONFIG), then the
# environment · (7) vitest's junit report: a file's suite time holds its hooks · (8) usage: no report, an unknown flag,
# a missing or unreadable report exit 2 · (9) the config is found from the script: <app>/scripts/ reads
# <app>/.github/ci/config, the file `new-app` writes
#
# Exit codes: 0 every case passed · 1 a case failed
# SC2015: `ok` and `bad` never fail.
# shellcheck disable=SC2015
set -uo pipefail

cd "$(dirname "$0")/../../.." || exit 1
SCRIPT="$PWD/packs/app-cloudflare/templates/scripts/test-budget.mjs"
[ -f "$SCRIPT" ] || { echo "test-budget.sh: $SCRIPT is missing" >&2; exit 1; }
command -v node >/dev/null || { echo "test-budget.sh: node is needed" >&2; exit 1; }

W="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-testbudget-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$W"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }

# The repo the reports are about: a root with a few test files, whose first lines the script may read.
ROOT="$W/app"
mkdir -p "$ROOT/test/integration" "$ROOT/test/unit" "$ROOT/test/other"
export CI_CONFIG="$W/none" # no config unless a case writes one
unset TEST_BUDGET_UNIT_S TEST_BUDGET_INTEGRATION_S TEST_BUDGET_RUN_S CI_INTEGRATION_GLOB

# vitest_json OUT ENTRY… — ENTRY is "path|startMs|endMs|testMs,testMs,…[|project]"; the path is made absolute under $ROOT.
vitest_json() {
  local out="$1" e path s t d proj sep='' items='' durs ds dsep
  shift
  for e in "$@"; do
    IFS='|' read -r path s t d proj <<<"$e"
    durs='' dsep=''
    for ds in ${d//,/ }; do durs="$durs$dsep"'{"title":"t","status":"passed","duration":'"$ds"'}'; dsep=','; done
    items="$items$sep"'{"name":"'"$ROOT/$path"'","startTime":'"$s"',"endTime":'"$t"',"status":"passed","assertionResults":['"$durs"']'
    [ -z "${proj:-}" ] || items="$items"',"projectName":"'"$proj"'"'
    items="$items}"
    sep=','
  done
  printf '{"numTotalTests":1,"startTime":0,"success":true,"testResults":[%s]}\n' "$items" > "$out"
}
# The script's stdout, stderr and exit code.
run() { (cd "$ROOT" && node "$SCRIPT" "$@" > "$W/out" 2> "$W/err"); }
all() { cat "$W/out" "$W/err"; }
code() { if [ "$3" = "$2" ]; then ok "$1: exit $2"; else bad "$1: want exit $2, got $3 ($(all | tr '\n' '|'))"; fi; }
says() { if grep -qF -- "$2" <<<"$(all)"; then ok "$1: says '$2'"; else bad "$1: lacks '$2' ($(all | tr '\n' '|'))"; fi; }
lacks() { if grep -qF -- "$2" <<<"$(all)"; then bad "$1: has '$2' ($(all | tr '\n' '|'))"; else ok "$1: lacks '$2'"; fi; }

echo "(1) under budget"
vitest_json "$W/a.json" "test/unit/a.test.ts|0|400|100,100" "test/unit/b.test.ts|0|300|300" "test/unit/c.test.ts|0|200|200" \
  "test/unit/d.test.ts|0|100|100" "test/unit/e.test.ts|0|50|50" "test/integration/i.test.ts|0|3000|1000,2000" \
  "test/unit/f.test.ts|0|20|20"
run --vitest "$W/a.json" --enforce; rc=$?
code "everything within budget" 0 "$rc"
says "everything within budget" "7 files"
says "everything within budget" "over budget: none"
says "everything within budget" "run total: 3.00 s, budget 60 s"
lacks "everything within budget" "OVER"
slow="$(sed -n '/^slowest:/,/^over budget/p' "$W/out" | grep -c 'test/')"
[ "$slow" = 5 ] && ok "everything within budget: the five slowest files are listed" || bad "everything within budget: $slow files listed, want 5"
first="$(sed -n '/^slowest:/{n;p;}' "$W/out")"
case "$first" in *"test/integration/i.test.ts"*) ok "everything within budget: the slowest first ($first)" ;; *) bad "the slowest is not first: $first" ;; esac
case "$first" in *"integration"*) ok "everything within budget: the kind is shown" ;; *) bad "no kind in: $first" ;; esac

echo "(2) a unit file over"
vitest_json "$W/b.json" "test/unit/a.test.ts|0|1500|1500" "test/unit/ok.test.ts|0|900|900"
run --vitest "$W/b.json"; rc=$?
code "a unit file over, no --enforce" 0 "$rc"; says "a unit file over, no --enforce" "OVER  test/unit/a.test.ts: 1.50 s, unit budget 1 s"
lacks "a unit file over, no --enforce" "test/unit/ok.test.ts:"
run --vitest "$W/b.json" --enforce; rc=$?
code "a unit file over, --enforce" 1 "$rc"; says "a unit file over, --enforce" "over budget"
vitest_json "$W/edge.json" "test/unit/a.test.ts|0|1000|1000"
run --vitest "$W/edge.json" --enforce; rc=$?
code "a file at exactly its budget" 0 "$rc"
# A file's time is the larger of its span and the sum of its tests: a slow test inside a short span still counts.
vitest_json "$W/sum.json" "test/unit/a.test.ts|0|100|700,700"
run --vitest "$W/sum.json" --enforce; rc=$?
code "tests that add up to more than the span" 1 "$rc"; says "tests that add up to more than the span" "1.40 s"

echo "(3) an integration file over, and what is integration"
vitest_json "$W/c.json" "test/integration/slow.test.ts|0|12000|12000" "test/integration/fine.test.ts|0|9000|9000"
run --vitest "$W/c.json" --enforce; rc=$?
code "an integration file over" 1 "$rc"; says "an integration file over" "OVER  test/integration/slow.test.ts: 12.0 s, integration budget 10 s"
lacks "an integration file over" "fine.test.ts:"
vitest_json "$W/c2.json" "src/db.int.test.ts|0|9000|9000" "test/unit/five.test.ts|0|5000|5000"
run --vitest "$W/c2.json" --enforce; rc=$?
code "*.int.test.* is integration; the same time as a unit file is over" 1 "$rc"
says "*.int.test.* is integration" "OVER  test/unit/five.test.ts: 5.00 s, unit budget 1 s"
lacks "*.int.test.* is integration" "OVER  src/db.int.test.ts"
vitest_json "$W/c3.json" "test/other/x.test.ts|0|5000|5000|integration" "test/other/y.test.ts|0|5000|5000"
run --vitest "$W/c3.json" --enforce; rc=$?
code "a project named integration" 1 "$rc"
says "a project named integration" "OVER  test/other/y.test.ts"
lacks "a project named integration" "OVER  test/other/x.test.ts"
printf "CI_INTEGRATION_GLOB='test/other/**'\n" > "$W/glob.cfg"
CI_CONFIG="$W/glob.cfg" run --vitest "$W/c3.json" --enforce; rc=$?
code "CI_INTEGRATION_GLOB" 0 "$rc"
printf "CI_INTEGRATION_GLOB='e2e-db/*.slow.ts test/other/x.test.ts'\n" > "$W/glob2.cfg"
CI_CONFIG="$W/glob2.cfg" run --vitest "$W/c3.json" --enforce; rc=$?
code "CI_INTEGRATION_GLOB with two globs" 1 "$rc"; says "CI_INTEGRATION_GLOB with two globs" "OVER  test/other/y.test.ts"

echo "(4) budget: breadth"
printf '// budget: breadth — walks every route once\nimport x from "x";\n' > "$ROOT/test/integration/leak.test.ts"
printf 'import x from "x";\n// no exemption here\n' > "$ROOT/test/integration/late.test.ts"
printf '/* budget: breadth - every parametrised case */\n' > "$ROOT/test/unit/matrix.test.ts"
{ for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do echo "// filler"; done; echo "// budget: breadth — too far down"; } > "$ROOT/test/unit/far.test.ts"
vitest_json "$W/d.json" "test/integration/leak.test.ts|0|19000|19000" "test/unit/matrix.test.ts|0|3000|3000" "test/unit/a.test.ts|0|100|100"
run --vitest "$W/d.json" --enforce; rc=$?
code "breadth files over their budget" 0 "$rc"
says "breadth files over their budget" "breadth  test/integration/leak.test.ts: 19.0 s, integration budget 10 s (walks every route once)"
says "breadth files over their budget" "breadth  test/unit/matrix.test.ts: 3.00 s, unit budget 1 s (every parametrised case)"
lacks "breadth files over their budget" "OVER"
vitest_json "$W/d2.json" "test/integration/late.test.ts|0|19000|19000"
run --vitest "$W/d2.json" --enforce; rc=$?
code "a slow file with no breadth comment" 1 "$rc"
vitest_json "$W/d3.json" "test/unit/far.test.ts|0|3000|3000" "test/integration/leak.test.ts|0|19000|19000"
run --vitest "$W/d3.json" --enforce; rc=$?
code "the comment is past line 12" 1 "$rc"; says "the comment is past line 12" "OVER  test/unit/far.test.ts"
vitest_json "$W/d4.json" "test/integration/leak.test.ts|0|19000|19000" "test/unit/a.test.ts|0|1500|1500"
run --vitest "$W/d4.json" --enforce; rc=$?
code "a breadth file next to a file over" 1 "$rc"; says "a breadth file next to a file over" "OVER  test/unit/a.test.ts"
# An exempt file's time still counts in the run total.
vitest_json "$W/d5.json" "test/integration/leak.test.ts|0|65000|65000"
run --vitest "$W/d5.json" --enforce; rc=$?
code "a breadth file that fills the run" 1 "$rc"; says "a breadth file that fills the run" "OVER"

echo "(5) the run total"
vitest_json "$W/e.json" "test/unit/a.test.ts|0|900|900" "test/unit/b.test.ts|900|1800|900" "test/unit/c.test.ts|60000|60900|900" \
  "test/unit/d.test.ts|60900|61800|900"
run --vitest "$W/e.json"; rc=$?
code "a run over 60 s, no --enforce" 0 "$rc"; says "a run over 60 s, no --enforce" "run total: 61.8 s, budget 60 s  OVER"
run --vitest "$W/e.json" --enforce; rc=$?
code "a run over 60 s, --enforce" 1 "$rc"
# Eight workers at once: 8 x 0.9 s of work is a 0.9 s run.
vitest_json "$W/e2.json" "test/unit/a.test.ts|0|900|900" "test/unit/b.test.ts|0|900|900" "test/unit/c.test.ts|0|900|900"
run --vitest "$W/e2.json" --enforce; rc=$?
code "parallel files" 0 "$rc"; says "parallel files" "run total: 0.90 s"
# Files that each run 20 s in parallel over 55 s of wall clock are within the run budget but over their own.
vitest_json "$W/e3.json" "test/integration/a.test.ts|0|9000|9000" "test/integration/b.test.ts|46000|55000|9000"
run --vitest "$W/e3.json" --enforce; rc=$?
code "a run of 55 s" 0 "$rc"
vitest_json "$W/e4.json" "test/integration/a.test.ts|0|9000|9000" "test/integration/b.test.ts|52000|61000|9000"
run --vitest "$W/e4.json" --vitest "$W/e2.json" --enforce; rc=$?
code "two reports add their wall clocks" 1 "$rc"; says "two reports add their wall clocks" "run total: 61.9 s"

echo "(6) overrides"
printf "TEST_BUDGET_UNIT_S=5\nTEST_BUDGET_INTEGRATION_S=\"20\"\nTEST_BUDGET_RUN_S=100 # the whole run\n" > "$W/ov.cfg"
vitest_json "$W/f.json" "test/unit/a.test.ts|0|3000|3000" "test/integration/b.test.ts|0|15000|15000" "test/unit/c.test.ts|20000|80000|60000"
CI_CONFIG="$W/ov.cfg" run --vitest "$W/f.json"; rc=$?
code "raised budgets from the config" 0 "$rc"; says "raised budgets from the config" "run total: 80.0 s, budget 100 s"
CI_CONFIG="$W/ov.cfg" run --vitest "$W/f.json" --enforce; rc=$?
code "raised budgets, --enforce" 1 "$rc"; says "raised budgets, --enforce" "OVER  test/unit/c.test.ts: 60.0 s, unit budget 5 s"
lacks "raised budgets, --enforce" "OVER  test/unit/a.test.ts"
lacks "raised budgets, --enforce" "OVER  test/integration/b.test.ts"
printf "TEST_BUDGET_UNIT_S=0.5\n" > "$W/low.cfg"
vitest_json "$W/f2.json" "test/unit/a.test.ts|0|700|700"
CI_CONFIG="$W/low.cfg" run --vitest "$W/f2.json" --enforce; rc=$?
code "a lowered budget" 1 "$rc"; says "a lowered budget" "unit budget 0.5 s"
CI_CONFIG="$W/low.cfg" TEST_BUDGET_UNIT_S=2 run --vitest "$W/f2.json" --enforce; rc=$?
code "the environment beats the config" 0 "$rc"
printf "# TEST_BUDGET_UNIT_S=5\n" > "$W/comment.cfg"
CI_CONFIG="$W/comment.cfg" run --vitest "$W/f2.json" --enforce; rc=$?
code "a commented-out setting is ignored" 0 "$rc"
printf "TEST_BUDGET_UNIT_S=fast\n" > "$W/bad.cfg"
CI_CONFIG="$W/bad.cfg" run --vitest "$W/f2.json"; rc=$?
code "a budget that is not a number" 2 "$rc"; says "a budget that is not a number" "TEST_BUDGET_UNIT_S=fast"

echo "(7) vitest junit"
# vitest's junit reporter: one suite per file, named by its path, whose time holds beforeAll and afterAll.
cat > "$W/vj.xml" <<'EOF2'
<?xml version="1.0" encoding="UTF-8" ?>
<testsuites name="vitest tests" tests="3" failures="0" errors="0" time="14.200">
    <testsuite name="test/integration/a.test.ts" timestamp="2026-11-30T10:00:00.000Z" hostname="runner" tests="2" failures="0" errors="0" skipped="0" time="12.500">
        <testcase classname="test/integration/a.test.ts" name="reads a row" time="0.010">
        </testcase>
        <testcase classname="test/integration/a.test.ts" name="writes a row" time="0.020">
        </testcase>
    </testsuite>
    <testsuite name="test/unit/b.test.ts" timestamp="2026-11-30T10:00:00.000Z" hostname="runner" tests="1" failures="0" errors="0" skipped="0" time="0.400">
        <testcase classname="test/unit/b.test.ts" name="adds" time="0.002">
        </testcase>
    </testsuite>
</testsuites>
EOF2
run --junit "$W/vj.xml" --enforce; rc=$?
code "vitest junit: a file's suite time holds its hooks" 1 "$rc"
says "vitest junit" "OVER  test/integration/a.test.ts: 12.5 s, integration budget 10 s"
lacks "vitest junit" "test/unit/b.test.ts:"
says "vitest junit" "2 files"
says "vitest junit" "run total: 14.2 s"

echo "(8) usage"
run; rc=$?
code "no report" 2 "$rc"; says "no report" "usage:"
run --vitest "$W/a.json" --bogus; rc=$?
code "an unknown flag" 2 "$rc"
run --vitest; rc=$?
code "a flag with no value" 2 "$rc"
run --vitest "$W/missing.json"; rc=$?
code "a missing report" 2 "$rc"; says "a missing report" "cannot read the vitest report"
printf 'not json' > "$W/junk.json"
run --vitest "$W/junk.json"; rc=$?
code "an unreadable report" 2 "$rc"
run --help; rc=$?
code "--help" 0 "$rc"

echo "(9) the config is found from the script: <app>/scripts/test-budget.mjs reads <app>/.github/ci/config"
APP="$W/scaffold"
mkdir -p "$APP/.github/ci" "$APP/scripts" "$APP/test/unit"
cp "$SCRIPT" "$APP/scripts/test-budget.mjs"
printf "CC_CI=1\nTEST_BUDGET_UNIT_S=5\n" > "$APP/.github/ci/config"
ROOT="$APP"
vitest_json "$W/app.json" "test/unit/a.test.ts|0|3000|3000"
app_run() { (cd "$APP" && env -u CI_CONFIG node scripts/test-budget.mjs "$@" > "$W/out" 2> "$W/err"); }
app_run --vitest "$W/app.json" --enforce; rc=$?
code "a 3 s unit file under the scaffold config's 5 s" 0 "$rc"
lacks "the scaffold config" "OVER"
rm "$APP/.github/ci/config"
app_run --vitest "$W/app.json" --enforce; rc=$?
code "the same file with no config: the default 1 s" 1 "$rc"; says "no config" "OVER  test/unit/a.test.ts: 3.00 s, unit budget 1 s"
# The text new-app writes: every budget commented out, so the defaults apply, and a line the user uncomments is read.
cp "$PWD/templates/_shared/ci/config" "$APP/.github/ci/config"
app_run --vitest "$W/app.json" --enforce; rc=$?
code "the shared config text, budgets commented out: the default 1 s" 1 "$rc"
sed -i.bak 's/^# TEST_BUDGET_UNIT_S=1$/TEST_BUDGET_UNIT_S=4/' "$APP/.github/ci/config"
app_run --vitest "$W/app.json" --enforce; rc=$?
code "an uncommented TEST_BUDGET_UNIT_S=4" 0 "$rc"
echo
printf '%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
