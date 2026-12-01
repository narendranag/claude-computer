#!/usr/bin/env bash
# tests/scaffold-pre-push.sh — templates/_shared/githooks/pre-push, the pre-push gate that new-app copies into every
# scaffold (docs/CI.md, "The pre-push gate"), driven by real `git push` into a bare origin.
#
# Usage: ./tests/scaffold-pre-push.sh
#
# Offline: `just`, `pnpm` and `prettier` are stubs that log where they ran and what they were asked. JUST_FAIL=1 makes
# `just pre-push` fail, JUST_NO_RECIPE=1 makes the justfile have no such recipe, PNPM_NO_OFFLINE=1 makes `--offline`
# installs fail, PRETTIER_FAIL=1 makes the Markdown check fail. The test-change check is the real one, copied from lib/ci/.
#
# Cases: (1) a code push runs test-change, then `just pre-push`, in a temporary worktree at the pushed commit with
# GIT_DIR unset, and says it is ok · (2) a push of content only runs the Markdown check and nothing else · (3) a
# failing recipe refuses the push, a failing Markdown check does, and so does a test changed without its trailer;
# none of them suggests skipping the hook · (4) uncommitted edits are not what is checked · (5) the budget leaves the
# recipe to CI, says so, and still lets the push through · (6) a new branch is checked against its merge-base, a
# deleted branch and a tag run nothing · (7) a package.json project installs from the lockfile first, offline, then
# prefer-offline · (8) without `just`, or with no pre-push recipe, or without prettier, it says what was not checked
# and lets the push through · (8a) the recipe runs through heavy when it is on the PATH and CI is unset · (9) no worktree is left behind
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile.
# SC2015: `ok` and `bad` never fail, so A && ok || bad is if-then-else here.
# SC2016: the stubs are written single-quoted on purpose; they expand when they run.
# shellcheck disable=SC2015,SC2016
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
HOOK="$ROOT/templates/_shared/githooks/pre-push"
[ -x "$HOOK" ] || { echo "tests/scaffold-pre-push.sh: the hook is not executable" >&2; exit 1; }

W="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-scaffold-prepush-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$W"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
why() { tr '\n' ' ' < "$W/out" | cut -c1-500; }

mkdir -p "$W/bin"
cat > "$W/bin/just" << 'EOF2'
#!/bin/sh
echo "just $* [in $(pwd)] GIT_DIR=${GIT_DIR:-unset}" >> "$STUB_LOG"
[ ! -f wip.txt ] || echo "wip-seen" >> "$STUB_LOG"
case "$1" in
  --summary) if [ -n "${JUST_NO_RECIPE:-}" ]; then echo "setup test lint"; else echo "lint pre-push setup test"; fi; exit 0 ;;
  pre-push) [ -z "${JUST_FAIL:-}" ] || { echo "the recipe found a problem"; exit 1; } ;;
esac
exit 0
EOF2
cat > "$W/bin/pnpm" << 'EOF2'
#!/bin/sh
echo "pnpm $* [in $(pwd)]" >> "$STUB_LOG"
case "$*" in *--offline*) [ -z "${PNPM_NO_OFFLINE:-}" ] || exit 1 ;; esac
exit 0
EOF2
cat > "$W/bin/prettier" << 'EOF2'
#!/bin/sh
echo "prettier $* [in $(pwd)]" >> "$STUB_LOG"
[ -z "${PRETTIER_FAIL:-}" ] || { echo "README.md is not formatted"; exit 1; }
exit 0
EOF2
# heavy: logs what it was asked to run (spaces as underscores, so no `just pre-push` count changes), then runs it.
cat > "$W/bin/heavy" << 'EOF2'
#!/bin/sh
a="$*"
echo "heavy[$(printf '%s' "$a" | tr ' ' _)]" >> "$STUB_LOG"
[ "$1" != -- ] || shift
exec "$@"
EOF2
chmod +x "$W/bin/just" "$W/bin/pnpm" "$W/bin/prettier" "$W/bin/heavy"
export STUB_LOG="$W/stub.log"

# A PATH with the stubs and nothing else that is a stub's name: the system's tools, no just, no prettier.
mkdir -p "$W/plain"
for t in git bash sh env mktemp rm cat sed awk grep sort tr cut head tail wc date dirname basename mkdir ls uname cmp cp mv find xargs; do
  p="$(command -v "$t" 2> /dev/null)" && ln -sf "$p" "$W/plain/$t"
done
ln -sf "$W/bin/pnpm" "$W/plain/pnpm"

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
unset CI # the hook runs on a Mac here; GitHub sets CI, which keeps heavy out, and case (8a) sets it on purpose

R=""
n=0
# A project on main with the scaffold's hook, scripts and config, pushed to a bare origin. $1 = pkg for a package.json.
fresh() {
  n=$((n + 1)); R="$W/app$n"
  git init -q --bare -b main "$W/o$n.git"
  mkdir -p "$R/.github/ci" "$R/.githooks" "$R/src" "$R/tests"
  cp "$ROOT/lib/ci/ci-lib.sh" "$ROOT/lib/ci/test-change.sh" "$R/.github/ci/"
  printf "CC_CI=1\nCI_SKIP='*.md docs/*'\nCI_KEEP='.github/* src/* tests/*'\n" > "$R/.github/ci/config"
  cp "$HOOK" "$R/.githooks/pre-push"
  echo "x = 1" > "$R/src/app.py"
  printf 'one\ntwo\n' > "$R/tests/test_app.py"
  printf '# app\n' > "$R/README.md"
  printf '# tasks\n' > "$R/TASKS.md"
  printf 'pre-push:\n    echo ok\n' > "$R/justfile"
  [ "${1:-}" != pkg ] || echo '{"name":"app"}' > "$R/package.json"
  git -C "$R" init -q -b main
  git -C "$R" config core.hooksPath .githooks
  git -C "$R" remote add origin "$W/o$n.git"
  git -C "$R" add -A && git -C "$R" commit -q -m base
  PATH="$W/bin:$PATH" git -C "$R" push -q origin main > /dev/null 2>&1
  : > "$STUB_LOG"
}
commit() {
  local msg="$1" f; shift
  for f in "$@"; do mkdir -p "$R/$(dirname "$f")"; echo "$msg" >> "$R/$f"; done
  git -C "$R" add -A && git -C "$R" commit -q -m "$msg"
}
# push [args…]: git push in $R with the stubs on the PATH (or $PUSH_PATH); the hook's output in $W/out; the exit code is git's.
push() {
  [ $# -gt 0 ] || set -- origin main
  (cd "$R" && PATH="${PUSH_PATH:-$W/bin:$PATH}" git push "$@" > "$W/out" 2>&1)
}
logged() { grep -c -- "$1" "$STUB_LOG" || true; }
# Does the log hold these, in this order?
ordered() {
  local pos=0 pat line
  for pat in "$@"; do
    line="$(grep -n -- "$pat" "$STUB_LOG" | head -1 | cut -d: -f1)"
    [ -n "$line" ] && [ "$line" -gt "$pos" ] || return 1
    pos="$line"
  done
}
remote_head() { git -C "$W/o$n.git" rev-parse "${1:-main}" 2> /dev/null || echo none; }
not_suggested() { if ! grep -q -- '--no-verify' "$W/out"; then ok "$1 and does not suggest skipping the hook"; else bad "$1 but suggests --no-verify ($(why))"; fi; }

echo "(1) a code push"
fresh; commit "code" src/app.py; push; rc=$?
if [ "$rc" = 0 ]; then ok "the push goes through"; else bad "the push goes through ($(why))"; fi
if grep -q 'pre-push: test-change ' "$W/out"; then ok "the test-change check ran, over the pushed range"; else bad "the test-change check ran ($(why))"; fi
if [ "$(logged 'just pre-push')" = 1 ]; then ok "just pre-push ran once"; else bad "just pre-push ran once ($(why))"; fi
if grep 'just pre-push' "$STUB_LOG" | grep -vq "in $R\]"; then ok "in a temporary worktree, not in the repo"; else bad "in a temporary worktree ($(why))"; fi
if grep -q 'just pre-push .*GIT_DIR=unset' "$STUB_LOG"; then ok "with GIT_DIR unset"; else bad "with GIT_DIR unset ($(why))"; fi
if ordered 'heavy\[--_just_pre-push\]' 'just pre-push'; then ok "the recipe runs through heavy when it is on the PATH"; else bad "the recipe runs through heavy ($(tr '\n' '|' < "$STUB_LOG"))"; fi
if grep -q 'pre-push: ok' "$W/out"; then ok "and says it is ok"; else bad "and says it is ok ($(why))"; fi
if [ "$(logged prettier)" = 0 ]; then ok "no Markdown changed, so no Markdown check"; else bad "no Markdown check ($(why))"; fi
if [ "$(logged pnpm)" = 0 ]; then ok "no package.json, so no install"; else bad "no install ($(why))"; fi

echo "(2) a push of content only"
fresh; commit "notes" README.md docs/a.md TASKS.md; push; rc=$?
if [ "$rc" = 0 ]; then ok "the push goes through"; else bad "the push goes through ($(why))"; fi
if grep -q 'prettier --check README.md TASKS.md \[in ' "$STUB_LOG"; then ok "Markdown is checked: the files that exist, in order"; else bad "Markdown is checked ($(cat "$STUB_LOG" | tr '\n' '|'))"; fi
if [ "$(logged 'just pre-push')" = 0 ]; then ok "the recipe does not run for content"; else bad "the recipe does not run for content ($(why))"; fi

echo "(3) a failing check refuses the push"
fresh; commit "code" src/app.py; JUST_FAIL=1 push; rc=$?
if [ "$rc" != 0 ] && grep -q 'the recipe found a problem' "$W/out" && grep -q 'push refused' "$W/out"; then ok "a failing just pre-push refuses, with its output"; else bad "a failing just pre-push refuses ($(why))"; fi
not_suggested "the refusal says what to do"
if [ "$(remote_head)" != "$(git -C "$R" rev-parse HEAD)" ]; then ok "and the remote has nothing new"; else bad "and the remote has nothing new ($(why))"; fi
fresh; commit "notes" README.md; PRETTIER_FAIL=1 push; rc=$?
if [ "$rc" != 0 ] && grep -q 'README.md is not formatted' "$W/out"; then ok "a failing Markdown check refuses"; else bad "a failing Markdown check refuses ($(why))"; fi
fresh; printf 'one\nCHANGED\n' > "$R/tests/test_app.py"; git -C "$R" add -A; git -C "$R" commit -q -m "edit a test"; push; rc=$?
if [ "$rc" != 0 ] && grep -q 'no Test-change: trailer' "$W/out"; then ok "a changed test with no Test-change: trailer refuses"; else bad "a changed test with no trailer refuses ($(why))"; fi
not_suggested "the refusal says what to do"
if [ "$(logged 'just pre-push')" = 0 ]; then ok "and nothing after the test-change check ran"; else bad "nothing after test-change ran ($(why))"; fi
fresh; printf 'one\nCHANGED\n' > "$R/tests/test_app.py"; git -C "$R" add -A; git -C "$R" commit -q -m "edit a test" -m "Test-change: the spec says so"; push; rc=$?
if [ "$rc" = 0 ]; then ok "with the trailer it goes through"; else bad "with the trailer it goes through ($(why))"; fi

echo "(4) what is pushed, not the working tree"
fresh; commit "code" src/app.py; echo "broken" > "$R/wip.txt"; push; rc=$?
if [ "$rc" = 0 ] && [ "$(logged wip-seen)" = 0 ]; then ok "an untracked file is not in the checked tree"; else bad "an untracked file is not in the checked tree ($(why))"; fi
rm -f "$R/wip.txt"

echo "(5) the budget"
fresh; commit "code" src/app.py; PRE_PUSH_BUDGET=0 push; rc=$?
if [ "$rc" = 0 ]; then ok "a budget of 0 still lets the push through"; else bad "a budget of 0 still lets the push through ($(why))"; fi
if grep -q 'left to CI' "$W/out" && grep -q 'just pre-push' "$W/out"; then ok "and says the recipe was left to CI"; else bad "and says the recipe was left to CI ($(why))"; fi
if [ "$(logged 'just pre-push')" = 0 ]; then ok "and did not run it"; else bad "and did not run it ($(why))"; fi

echo "(6) new branch, deleted branch, tag"
fresh; git -C "$R" checkout -q -b topic; commit "code" src/app.py; push origin topic; rc=$?
if [ "$rc" = 0 ] && grep -q 'pre-push: test-change ' "$W/out" && [ "$(logged 'just pre-push')" = 1 ]; then ok "a new branch is checked against its merge-base"; else bad "a new branch is checked ($(why))"; fi
if [ "$(remote_head topic)" = "$(git -C "$R" rev-parse HEAD)" ]; then ok "and its commits are on the remote"; else bad "and its commits are on the remote ($(why))"; fi
: > "$STUB_LOG"; push origin :topic; rc=$?
if [ "$rc" = 0 ] && [ "$(logged just)" = 0 ]; then ok "deleting a branch runs nothing"; else bad "deleting a branch runs nothing ($(why))"; fi
git -C "$R" tag v1; push origin v1; rc=$?
if [ "$rc" = 0 ] && [ "$(logged just)" = 0 ]; then ok "a tag push runs nothing and goes through"; else bad "a tag push runs nothing ($(why))"; fi

echo "(7) a package.json project installs first"
fresh pkg; commit "code" src/app.py; push; rc=$?
if [ "$rc" = 0 ] && ordered "pnpm install --frozen-lockfile --offline" "just pre-push"; then ok "pnpm install --frozen-lockfile --offline, then the recipe"; else bad "install, then the recipe ($(why))"; fi
fresh pkg; commit "code" src/app.py; PNPM_NO_OFFLINE=1 push; rc=$?
if [ "$rc" = 0 ] && grep -q 'pnpm install --frozen-lockfile --prefer-offline' "$STUB_LOG"; then ok "--offline failing falls back to --prefer-offline"; else bad "--offline falls back ($(why))"; fi

echo "(8) what is missing is said, not failed"
fresh; commit "code" src/app.py; PUSH_PATH="$W/plain" push; rc=$?
if [ "$rc" = 0 ] && grep -q 'just is not installed' "$W/out"; then ok "no just: the recipe is reported as not run, and the push goes through"; else bad "no just ($(why))"; fi
fresh; commit "code" src/app.py; JUST_NO_RECIPE=1 push; rc=$?
if [ "$rc" = 0 ] && grep -q 'no pre-push recipe' "$W/out" && [ "$(logged 'just pre-push')" = 0 ]; then ok "a justfile with no pre-push recipe: said, not run, not failed"; else bad "no recipe ($(why))"; fi
fresh; commit "notes" README.md; PUSH_PATH="$W/plain" push; rc=$?
if [ "$rc" = 0 ] && grep -q 'prettier is not installed' "$W/out"; then ok "no prettier: Markdown is reported as left to CI"; else bad "no prettier ($(why))"; fi

echo "(8a) heavy is used only on a machine that has it, and never in CI"
mkdir -p "$W/justonly"; ln -sf "$W/bin/just" "$W/justonly/just"
fresh; commit "code" src/app.py; PUSH_PATH="$W/plain:$W/justonly" push; rc=$?
if [ "$rc" = 0 ] && [ "$(logged 'just pre-push')" = 1 ] && [ "$(logged 'heavy')" = 0 ]; then ok "without heavy the recipe runs by itself"; else bad "no heavy ($(why))"; fi
fresh; commit "code" src/app.py; CI=1 push; rc=$?
if [ "$rc" = 0 ] && [ "$(logged 'just pre-push')" = 1 ] && [ "$(logged 'heavy')" = 0 ]; then ok "with CI set the recipe does not go through heavy"; else bad "CI set ($(why))"; fi

echo "(8b) an app in a subfolder (CI_APP_DIR) and notes left out of the Markdown check (CI_MD_SKIP)"
fresh pkg
mkdir -p "$R/studio/src"
printf '{"name":"studio"}\n' > "$R/studio/package.json"
printf 'pre-push:\n    echo ok\n' > "$R/studio/justfile"
printf "CC_CI=1\nCI_APP_DIR='studio'\nCI_SKIP='*'\nCI_KEEP='studio/* .github/*'\nCI_MD_SKIP='README.md'\n" > "$R/.github/ci/config"
git -C "$R" add -A && git -C "$R" commit -q -m "an app in studio/"
: > "$STUB_LOG"
commit "code" studio/src/app.ts; push; rc=$?
if [ "$rc" = 0 ]; then ok "the push goes through"; else bad "the push goes through ($(why))"; fi
if grep -qE 'pnpm install --frozen-lockfile --offline \[in .*/studio\]' "$STUB_LOG"; then ok "the install runs in the app's folder"; else bad "the install runs in studio/ ($(tr '\n' '|' < "$STUB_LOG"))"; fi
if grep -qE 'just pre-push \[in .*/studio\]' "$STUB_LOG"; then ok "just pre-push runs in the app's folder"; else bad "just pre-push runs in studio/ ($(tr '\n' '|' < "$STUB_LOG"))"; fi
: > "$STUB_LOG"
commit "notes" README.md TASKS.md; push; rc=$?
if grep -q 'prettier --check TASKS.md \[in ' "$STUB_LOG"; then ok "a note in CI_MD_SKIP is not checked, the others are"; else bad "README.md left out ($(tr '\n' '|' < "$STUB_LOG"))"; fi

echo "(9) cleanup"
if [ "$(git -C "$R" worktree list | wc -l | tr -d ' ')" = 1 ]; then ok "no worktree is left behind"; else bad "no worktree is left behind ($(why))"; fi
if [ "$(grep -c -- '--no-verify' "$HOOK")" = 0 ]; then ok "the hook never mentions skipping itself"; else bad "the hook mentions --no-verify"; fi

printf '%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
