#!/usr/bin/env bash
# tests/scaffold-cli-budget.sh — templates/cli/scripts/test_budget.py, the per-file time budget the cli scaffold's
# `just test` enforces and its CI prints (docs/TESTING.md, "Speed and reliability"), against pytest junit files.
#
# Usage: ./tests/scaffold-cli-budget.sh
#
# The script is Python's standard library only, so it runs with python3. Most cases use hand-written junit files with
# known times; the last one runs a real pytest (through `uv run --offline`, when uv has pytest in its cache) on a test
# whose fixture sleeps in setup and teardown, to show that the time it reads includes both.
#
# Cases: (1) a file within budget passes and is listed · (2) a unit file over 1 s fails, and a file at exactly 1 s
# does not · (3) an integration file is held to 10 s, by folder, and a file in another folder to the unit budget ·
# (4) the whole run is held to 60 s · (5) the config's variables beat the defaults, and an empty one means the
# default · (6) --print-only reports everything and never fails · (7) a file that says `# budget: breadth` is
# exempt and listed as such · (8) a testcase's time counts every testcase of the file, and two files are two lines ·
# (9) a missing or malformed junit file is a usage error, not a pass · (10) a real pytest run counts setup and teardown
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile.
# SC2046: the generated list of testcases is one argument each, on purpose.
# shellcheck disable=SC2046
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
SCRIPT="$ROOT/templates/cli/scripts/test_budget.py"
command -v python3 > /dev/null || { echo "python3 is required" >&2; exit 1; }

W="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-cli-budget-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$W"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
says() { if grep -qF -- "$1" "$W/out"; then ok "says: $1"; else bad "no '$1' in: $(tr '\n' '|' < "$W/out" | cut -c1-500)"; fi; }
lacks() { if grep -qF -- "$1" "$W/out"; then bad "has '$1': $(tr '\n' '|' < "$W/out" | cut -c1-500)"; else ok "no: $1"; fi; }

# junit FILE CASE…: a junit file; each CASE is path:time (one testcase of that file)
junit() {
  local out="$1" c f t; shift
  { printf '<?xml version="1.0" encoding="utf-8"?><testsuites><testsuite name="pytest">'
    for c in "$@"; do
      f="${c%:*}"; t="${c##*:}"
      printf '<testcase classname="%s" name="t" file="%s" line="1" time="%s" />' "$(printf '%s' "${f%.py}" | tr / .)" "$f" "$t"
    done
    printf '</testsuite></testsuites>\n'
  } > "$out"
}
# run ARGS…: the script, in a folder of its own, output in $W/out
run() { (cd "$W/proj" && python3 "$SCRIPT" "$@") > "$W/out" 2>&1; }
mkdir -p "$W/proj"
unset TEST_BUDGET_UNIT_S TEST_BUDGET_INTEGRATION_S TEST_BUDGET_RUN_S CI_INTEGRATION_GLOB

echo "(1) within budget"
junit "$W/j1.xml" tests/unit/test_a.py:0.25 tests/unit/test_a.py:0.25
run "$W/j1.xml"; rc=$?
is "$rc" "0" "exit 0"
says "tests/unit/test_a.py"
says "0.50 s"
says "within budget"

echo "(2) a unit file over 1 s"
junit "$W/j2.xml" tests/unit/test_slow.py:0.6 tests/unit/test_slow.py:0.7
run "$W/j2.xml"; rc=$?
is "$rc" "1" "exit 1"
says "OVER"
says "tests/unit/test_slow.py"
says "1.30 s > 1 s"
junit "$W/j2b.xml" tests/unit/test_edge.py:1.0
run "$W/j2b.xml"; rc=$?
is "$rc" "0" "a file at exactly 1 s passes"
junit "$W/j2c.xml" tests/unit/test_edge.py:1.01
run "$W/j2c.xml"; rc=$?
is "$rc" "1" "a file at 1.01 s fails"

echo "(3) integration files, by folder"
junit "$W/j3.xml" tests/integration/test_flow.py:9.9
run "$W/j3.xml"; rc=$?
is "$rc" "0" "an integration file at 9.9 s passes"
says "integration"
junit "$W/j3b.xml" tests/integration/test_flow.py:10.5
run "$W/j3b.xml"; rc=$?
is "$rc" "1" "an integration file at 10.5 s fails"
says "10.50 s > 10 s"
junit "$W/j3c.xml" tests/other/test_x.py:2.0
run "$W/j3c.xml"; rc=$?
is "$rc" "1" "a file outside tests/integration/ is held to the unit budget"

echo "(4) the whole run"
junit "$W/j4.xml" $(i=0; while [ "$i" -lt 70 ]; do echo "tests/unit/test_$i.py:0.9"; i=$((i + 1)); done)
run "$W/j4.xml"; rc=$?
is "$rc" "1" "70 files of 0.9 s, each within budget, are 63 s: over the run budget"
says "run: 63.00 s > 60 s"
junit "$W/j4b.xml" $(i=0; while [ "$i" -lt 60 ]; do echo "tests/unit/test_$i.py:1.0"; i=$((i + 1)); done)
run "$W/j4b.xml"; rc=$?
is "$rc" "0" "60 files of 1.0 s are exactly 60 s: within"

echo "(5) the config's variables"
TEST_BUDGET_UNIT_S=2 run "$W/j2.xml"; rc=$?
is "$rc" "0" "TEST_BUDGET_UNIT_S=2: a 1.3 s unit file passes"
TEST_BUDGET_UNIT_S="" run "$W/j2.xml"; rc=$?
is "$rc" "1" "an empty TEST_BUDGET_UNIT_S is the default, 1 s"
TEST_BUDGET_INTEGRATION_S=12 run "$W/j3b.xml"; rc=$?
is "$rc" "0" "TEST_BUDGET_INTEGRATION_S=12: a 10.5 s integration file passes"
TEST_BUDGET_RUN_S=100 run "$W/j4.xml"; rc=$?
is "$rc" "0" "TEST_BUDGET_RUN_S=100: 63 s passes"
CI_INTEGRATION_GLOB='tests/slowlane/*' run "$W/j3b.xml"; rc=$?
is "$rc" "1" "CI_INTEGRATION_GLOB replaces the folder: tests/integration/ is now unit"
junit "$W/j5.xml" tests/slowlane/test_y.py:5.0
CI_INTEGRATION_GLOB='tests/slowlane/*' run "$W/j5.xml"; rc=$?
is "$rc" "0" "and tests/slowlane/ gets 10 s"

echo "(6) --print-only"
run --print-only "$W/j2.xml"; rc=$?
is "$rc" "0" "an over-budget file does not fail in CI"
says "OVER"
says "tests/unit/test_slow.py"

echo "(7) a file that says it is slow on purpose"
mkdir -p "$W/proj/tests/unit"
printf '# budget: breadth — walks every route\nimport pytest\n' > "$W/proj/tests/unit/test_routes.py"
junit "$W/j7.xml" tests/unit/test_routes.py:5.0
run "$W/j7.xml"; rc=$?
is "$rc" "0" "a breadth file at 5 s passes"
says "breadth"
lacks "OVER"
printf 'import pytest\n# budget: breadth\n' > "$W/proj/tests/unit/test_late.py"
printf '%s\n' '"""doc"""' '' '' '' '' '' '' '' '' '' '' '# budget: breadth — too late to count' > "$W/proj/tests/unit/test_late2.py"
junit "$W/j7b.xml" tests/unit/test_late2.py:5.0
run "$W/j7b.xml"; rc=$?
is "$rc" "1" "the comment counts only in a file's first 10 lines"

echo "(8) a file is its testcases together"
junit "$W/j8.xml" tests/unit/test_a.py:0.5 tests/unit/test_b.py:0.9 tests/unit/test_a.py:0.4
run "$W/j8.xml"; rc=$?
is "$rc" "0" "test_a.py is 0.9 s and test_b.py 0.9 s: both within"
says "0.90 s  tests/unit/test_a.py"
says "0.90 s  tests/unit/test_b.py"

echo "(9) bad input"
run "$W/none.xml"; rc=$?
is "$rc" "2" "a missing junit file is exit 2"
printf 'not xml' > "$W/bad.xml"
run "$W/bad.xml"; rc=$?
is "$rc" "2" "a malformed one is exit 2"
run; rc=$?
is "$rc" "2" "no argument is exit 2"
run --help; rc=$?
is "$rc" "0" "--help exits 0"
says "TEST_BUDGET_UNIT_S"

echo "(10) a real pytest run counts setup and teardown"
mkdir -p "$W/real/tests/unit"
printf 'import time\nimport pytest\n\n\n@pytest.fixture\ndef slow():\n    time.sleep(0.4)\n    yield\n    time.sleep(0.4)\n\n\ndef test_quick(slow):\n    assert 1 + 1 == 2\n' > "$W/real/tests/unit/test_fixture.py"
if (cd "$W/real" && uv run --offline --no-project --with pytest python -m pytest -q -p no:cacheprovider -o junit_family=xunit1 --junitxml=junit.xml) > "$W/real.log" 2>&1; then
  TEST_BUDGET_UNIT_S=0.5 bash -c "cd '$W/real' && python3 '$SCRIPT' junit.xml" > "$W/out" 2>&1; rc=$?
  is "$rc" "1" "a 0.5 s budget fails a test whose body takes no time: the 0.8 s of setup and teardown is in the file's time"
  says "tests/unit/test_fixture.py"
  (cd "$W/real" && python3 "$SCRIPT" junit.xml) > "$W/out" 2>&1; rc=$?
  is "$rc" "0" "and the default 1 s budget passes the same file"
else
  printf '    skip: uv has no pytest in its offline cache (%s)\n' "$(tail -1 "$W/real.log")"
fi

printf '%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
