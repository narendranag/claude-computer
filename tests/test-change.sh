#!/usr/bin/env bash
# tests/test-change.sh — lib/ci/test-change.sh, the Test-change: trailer check (docs/CI.md, "The pre-push
# gate"; docs/TESTING.md), in throwaway git repos.
#
# Usage: ./tests/test-change.sh
#
# Cases: (1) additions pass: a new test file, lines added to an old one, no tests at all · (2) a commit that
# modifies lines in an existing test, a snapshot, a test config or a test helper needs a Test-change: trailer ·
# (3) a deleted test file and a test moved elsewhere count · (4) the trailer must be a real one: in the last
# paragraph, not in the body, not empty · (5) each commit in the range is checked against its own diff, merge
# commits are skipped · (6) with no base (empty, all zeros, an unknown sha) the base is the merge-base with
# origin/main; with no origin/main, every commit · (7) what it prints: the commit and the file · (8) a skip,
# `.only`, todo, xfail and their spellings added to a test need the trailer, a plain new test does not, and the
# trailer sits next to Co-Authored-By · (9) a binary snapshot · (10) a bad argument exits 2
#
# Exit codes: 0 every case passed · 1 a case failed
# SC2015: `ok` and `bad` never fail. SC2016: the single quotes in a message are text.
# shellcheck disable=SC2015,SC2016
#
# bash 3.2: no arrays, no mapfile.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/lib/ci/test-change.sh"
[ -x "$SCRIPT" ] || { echo "tests/test-change.sh: $SCRIPT is not executable" >&2; exit 1; }

# shellcheck source=tests/home.sh
. "$(dirname "$0")/home.sh"
W="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-testchange-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$W" "$CC_HOME"' EXIT

PASS=0
FAIL=0
ok() { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }

unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

R=""
n=0
# A repo on main with one commit of code and tests; origin/main is that commit. The work goes on `feature`.
fresh() {
  n=$((n + 1)); R="$W/r$n"
  mkdir -p "$R" && git -C "$R" init -q -b main
  mkdir -p "$R/test" "$R/src" "$R/e2e"
  printf 'a\nb\nc\n' > "$R/test/unit.test.ts"
  printf 'a\nb\n' > "$R/e2e/smoke.spec.ts"
  printf 'a\nb\n' > "$R/src/app.ts"
  printf 'x\ny\n' > "$R/vitest.config.ts"
  printf 'x\ny\n' > "$R/playwright.config.ts"
  mkdir -p "$R/test/__snapshots__"; printf 's1\ns2\n' > "$R/test/__snapshots__/a.snap"
  git -C "$R" add -A && git -C "$R" commit -q -m base
  git -C "$R" update-ref refs/remotes/origin/main HEAD
  git -C "$R" checkout -q -b feature
}
# commit <message>: commits whatever is changed in the work tree.
commit() { git -C "$R" add -A && git -C "$R" commit -q -m "$1"; }
# run [args…]: the script's exit code, its output in $W/log.
run() { (cd "$R" && "$SCRIPT" "$@" > "$W/log" 2>&1); }
want() { # want <name> <exit> <args…>  [text the output has, in $WANT_TEXT]
  local name="$1" code="$2" rc=0
  shift 2
  run "$@" || rc=$?
  if [ "$rc" != "$code" ]; then bad "$name: want exit $code, got $rc ($(tr '\n' ' ' < "$W/log"))"; return; fi
  if [ -n "${WANT_TEXT:-}" ] && ! grep -qF -- "$WANT_TEXT" "$W/log"; then
    bad "$name: output lacks '$WANT_TEXT' ($(tr '\n' ' ' < "$W/log"))"; return
  fi
  ok "$name: exit $code${WANT_TEXT:+, says '$WANT_TEXT'}"
}
B() { git -C "$R" rev-parse origin/main; }
# edit: rewrite the unit test so a line changes.
edit() { printf 'CHANGED\nb\nc\n' > "$R/test/unit.test.ts"; }

echo "(1) additions pass"
fresh; echo "new" > "$R/test/new.test.ts"; commit "add a test"
want "a new test file" 0 "$(B)" HEAD
fresh; echo "d" >> "$R/test/unit.test.ts"; echo "d" >> "$R/e2e/smoke.spec.ts"; echo "d" >> "$R/vitest.config.ts"; commit "lines added to old tests"
want "lines added to existing tests and a config" 0 "$(B)" HEAD
fresh; echo "z" >> "$R/src/app.ts"; commit "code only"
want "no test touched" 0 "$(B)" HEAD
fresh; echo "snap" > "$R/test/__snapshots__/b.snap"; echo "n" > "$R/test/new.spec.tsx"; commit "new snapshot and spec"
want "a new snapshot and a new spec file" 0 "$(B)" HEAD
fresh
want "an empty range" 0 "$(B)" HEAD

echo "(2) modified lines in an existing test file need the trailer"
for f in test/unit.test.ts e2e/smoke.spec.ts vitest.config.ts playwright.config.ts test/__snapshots__/a.snap; do
  fresh; printf 'CHANGED\nb\nc\n' > "$R/$f"; commit "edit $f"
  WANT_TEXT="$f" want "a modified $f" 1 "$(B)" HEAD
done
fresh; printf 'a\nb\n' > "$R/test/unit.test.ts"; commit "drop a line"
WANT_TEXT="test/unit.test.ts" want "a deleted line (no added line)" 1 "$(B)" HEAD
fresh; mkdir -p "$R/tests"; printf 'h\n' > "$R/tests/helper.ts"; commit "add helper"; printf 'H\n' > "$R/tests/helper.ts"; commit "edit helper"
WANT_TEXT="tests/helper.ts" want "a test helper under tests/" 1 "$(B)" HEAD
fresh; mkdir -p "$R/pkg/e2e"; printf 'h\n' > "$R/pkg/e2e/a.ts"; commit "nested e2e"; printf 'H\n' > "$R/pkg/e2e/a.ts"; commit "edit nested e2e"
WANT_TEXT="pkg/e2e/a.ts" want "a test directory below the root" 1 "$(B)" HEAD
fresh; printf 'CHANGED\n' > "$R/src/app.ts"; commit "edit code"
want "a modified source file is not a test" 0 "$(B)" HEAD

echo "(3) deleted and moved test files"
fresh; git -C "$R" rm -q test/unit.test.ts; commit "remove a test file"
WANT_TEXT="test/unit.test.ts (deleted)" want "a deleted test file" 1 "$(B)" HEAD
fresh; git -C "$R" mv test/unit.test.ts src/unit.test.ts; commit "move a test file"
WANT_TEXT="test/unit.test.ts" want "a test file moved out of test/" 1 "$(B)" HEAD
fresh; git -C "$R" rm -q src/app.ts; commit "remove code"
want "a deleted source file" 0 "$(B)" HEAD

echo "(4) the trailer must be a real one"
fresh; edit
git -C "$R" add -A; git -C "$R" commit -q -m "fix expected value" -m "The old value was wrong.

Test-change: the spec says 3, not 2"
want "a trailer in the last paragraph" 0 "$(B)" HEAD
fresh; edit
git -C "$R" add -A; git -C "$R" commit -q -m "fix expected value" -m "Test-change: the spec says 3, not 2

More words after it, so it is in the body, not the trailer block."
WANT_TEXT="no Test-change: trailer" want "a Test-change line in the body, followed by prose" 1 "$(B)" HEAD
fresh; edit
git -C "$R" add -A; git -C "$R" commit -q -m "fix expected value

Test-change:"
want "an empty trailer" 1 "$(B)" HEAD
fresh; edit
git -C "$R" add -A; git -C "$R" commit -q -m "fix expected value

Test-change:   "
want "a trailer of blanks" 1 "$(B)" HEAD
fresh; edit
git -C "$R" add -A; git -C "$R" commit -q -m "fix expected value

Signed-off-by: t <t@example.com>"
want "another trailer is not this one" 1 "$(B)" HEAD
fresh; edit
git -C "$R" add -A; git -C "$R" commit -q -m "fix expected value

Test-change: the spec says 3
Signed-off-by: t <t@example.com>"
want "the trailer among others" 0 "$(B)" HEAD
fresh; edit
git -C "$R" add -A; git -C "$R" commit -q -m "Test-change: in the subject"
want "the trailer text in the subject line" 1 "$(B)" HEAD
fresh; edit
git -C "$R" add -A; git -C "$R" commit -q -m "fix expected value

Not a Test-change: line, just a sentence that mentions one."
want "the words in a sentence" 1 "$(B)" HEAD

echo "(5) each commit by its own diff"
fresh; edit
git -C "$R" add -A; git -C "$R" commit -q -m "edit test" -m "Test-change: ok"
echo "later" >> "$R/src/app.ts"; commit "then code, no trailer needed"
want "a trailer on one commit doesn't cover the next one's change" 0 "$(B)" HEAD
printf 'AGAIN\nb\nc\n' > "$R/test/unit.test.ts"; commit "edit the test again, no trailer"
WANT_TEXT="edit the test again" want "the second edit has none" 1 "$(B)" HEAD
fresh; edit; commit "edit test, no trailer"
git -C "$R" revert --no-edit HEAD > /dev/null
WANT_TEXT="edit test, no trailer" want "a commit that was reverted is still a commit in the range" 1 "$(B)" HEAD
fresh; echo "t" > "$R/test/t.test.ts"; commit "feature work"
git -C "$R" checkout -q main; git -C "$R" checkout -q -b side
edit; git -C "$R" add -A; git -C "$R" commit -q -m "side edit" -m "Test-change: ok"
git -C "$R" checkout -q feature; git -C "$R" merge -q --no-ff side -m "merge side" 2> /dev/null
want "a merge commit is skipped; its parents are in the range" 0 "$(B)" HEAD

echo "(6) with no base"
fresh; edit; commit "edit test, no trailer"
WANT_TEXT="edit test, no trailer" want "an empty base: the merge-base with origin/main" 1 "" HEAD
WANT_TEXT="edit test, no trailer" want "an all-zero base (a pushed new branch)" 1 0000000000000000000000000000000000000000 HEAD
WANT_TEXT="edit test, no trailer" want "a base this clone doesn't have" 1 1111111111111111111111111111111111111111 HEAD
fresh; edit; commit "edit test, no trailer"
want "no arguments at all: the same fallback" 1
fresh; edit; git -C "$R" add -A; git -C "$R" commit -q -m "edit" -m "Test-change: ok"
want "the merge-base fallback, with a trailer" 0 "" HEAD
# a commit already on origin/main is not checked again
fresh; edit; commit "edit test, no trailer"; git -C "$R" update-ref refs/remotes/origin/main HEAD
want "what is already on origin/main is out of range" 0 "" HEAD
fresh; edit; commit "edit test, no trailer"; git -C "$R" update-ref -d refs/remotes/origin/main
WANT_TEXT="edit test, no trailer" want "no origin/main: every commit is checked" 1 "" HEAD
# the merge-base, not origin/main's tip: main moved on after the branch was made
fresh; edit; commit "edit test, no trailer"
git -C "$R" checkout -q main; echo "m" >> "$R/src/app.ts"; git -C "$R" add -A; git -C "$R" commit -q -m "main moved"
git -C "$R" update-ref refs/remotes/origin/main HEAD; git -C "$R" checkout -q feature
WANT_TEXT="edit test, no trailer" want "origin/main moved on: only the branch's own commits, still checked" 1 "" HEAD
# an explicit base is used as given
fresh; edit; commit "edit test, no trailer"; X="$(git -C "$R" rev-parse HEAD)"; echo "later" >> "$R/src/app.ts"; commit "code"
want "an explicit base after the offending commit: it is out of range" 0 "$X" HEAD
# and HEAD need not be the checked-out commit
fresh; edit; commit "edit test, no trailer"; X="$(git -C "$R" rev-parse HEAD)"; git -C "$R" checkout -q main
WANT_TEXT="edit test, no trailer" want "a head that is not checked out" 1 "$(B)" "$X"

echo "(7) what it prints"
fresh; edit; git -C "$R" rm -q e2e/smoke.spec.ts; commit "two test edits"
run "$(B)" HEAD
for t in "two test edits" "test/unit.test.ts" "e2e/smoke.spec.ts (deleted)" "Test-change:"; do
  if grep -qF -- "$t" "$W/log"; then ok "prints: $t"; else bad "output lacks '$t' ($(tr '\n' ' ' < "$W/log"))"; fi
done
fresh; echo "z" >> "$R/src/app.ts"; commit "code"
run "$(B)" HEAD
if grep -q '^test-change: ok' "$W/log"; then ok "a pass says ok"; else bad "a pass prints no ok line"; fi

echo "(8) weakening by addition, and the trailer next to Co-Authored-By"
# Each spelling is added to an existing test file; one new file with a skip too.
while IFS='|' read -r label line; do
  [ -n "$label" ] || continue
  fresh; printf '%s\n' "$line" >> "$R/test/unit.test.ts"; commit "add $label"
  WANT_TEXT="adds a skip or .only" want "an added $label needs the trailer" 1 "$(B)" HEAD
done <<'EOF'
.skip|it.skip('x', () => {})
.only|test.only('x', () => {})
.todo|it.todo('x')
.fixme|test.fixme('x', () => {})
skipIf|it.skipIf(isCI)('x', () => {})
xit|xit('x', () => {})
xdescribe|xdescribe('x', () => {})
fit|fit('x', () => {})
test.todo|test.todo('x')
xtest|xtest('x', () => {})
fdescribe|fdescribe('x', () => {})
pytest.skip|    pytest.skip("later")
pytest.mark.skip|@pytest.mark.skip
pytest.mark.xfail|@pytest.mark.xfail
EOF
fresh; printf "xit('x', () => {})\n" > "$R/test/new.test.ts"; commit "a new file that skips"
want "a new test file with xit needs the trailer" 1 "$(B)" HEAD
fresh; printf "it('skips nothing', () => {})\n" >> "$R/test/unit.test.ts"; commit "a plain new test"
want "a plain added test still passes" 0 "$(B)" HEAD
fresh; printf "it('fits the screen', () => {})\nit('is fixed', () => {})\n" >> "$R/test/unit.test.ts"; commit "words that contain the keywords"
want "fit, fixed and skipped as part of other words pass" 0 "$(B)" HEAD
fresh; printf "it.skip('x', () => {})\n" >> "$R/src/app.ts"; commit "a skip in code, not in a test"
want "a skip outside a test file is not this check's business" 0 "$(B)" HEAD
fresh; printf "it.skip('x', () => {})\n" >> "$R/test/unit.test.ts"; git -C "$R" add -A
git -C "$R" commit -q -m "skip" -m "Test-change: the dependency is down until Friday"
want "an added skip with the trailer" 0 "$(B)" HEAD
fresh; edit; git -C "$R" add -A
git -C "$R" commit -q -m "edit" -m "Test-change: the spec changed
Co-Authored-By: A <a@example.com>"
want "Test-change in the same block as Co-Authored-By counts" 0 "$(B)" HEAD
fresh; edit; git -C "$R" add -A
git -C "$R" commit -q -m "edit" -m "Test-change: the spec changed" -m "Co-Authored-By: A <a@example.com>"
want "Test-change in its own paragraph above Co-Authored-By does not count" 1 "$(B)" HEAD

echo "(9) a binary snapshot"
fresh; printf '\000\001\002' > "$R/test/__snapshots__/img.snap"; commit "add a binary snapshot"
want "a new binary snapshot passes" 0 "$(B)" HEAD
git -C "$R" update-ref refs/remotes/origin/main HEAD
printf '\000\001\003' > "$R/test/__snapshots__/img.snap"; commit "change a binary snapshot"
WANT_TEXT="test/__snapshots__/img.snap" want "a changed binary snapshot needs the trailer" 1 "$(B)" HEAD

echo "(10) bad arguments"
fresh
want "three arguments" 2 a b c
want "a head that is not a commit" 2 "" nonexistent-ref
run a b c
if grep -q 'usage: test-change.sh' "$W/log"; then ok "a usage line is printed for a bad call"; else bad "no usage line: $(tr '\n' ' ' < "$W/log")"; fi
want "--help" 0 --help
if grep -q 'Exit codes' "$W/log"; then ok "--help prints the header"; else bad "--help: $(tr '\n' ' ' < "$W/log")"; fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
