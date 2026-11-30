#!/usr/bin/env bash
# tests/ci-lib.sh — lib/ci/ci-lib.sh: the one place a project's .github/ci/config is read, and the one
# definition of "content" the CI scripts share.
#
# Usage: ./tests/ci-lib.sh
#
# Each case sources the library in a fresh bash, in a throwaway folder, and prints what it set. Nothing
# reaches the network and nothing reads a real project's config.
# Cases: (1) no config: the built-in defaults · (2) the config's values are read · (3) the environment
# overrides the config, one variable at a time, and an empty value counts · (4) where the config is
# found: the repository's top folder from any folder below it, no repository, CI_CONFIG · (5) a missing
# CI_CONFIG exits 5 · (6) ci_is_code: content, code, KEEP over SKIP · (7) a glob in the config is never
# expanded against the working folder
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile.
# SC2016: the single quotes in a message are text.
# shellcheck disable=SC2016
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LIB="$ROOT/lib/ci/ci-lib.sh"
[ -f "$LIB" ] || { echo "tests/ci-lib.sh: $LIB is missing" >&2; exit 1; }

# shellcheck source=tests/home.sh
. "$(dirname "$0")/home.sh"
W="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-ci-lib-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$W" "$CC_HOME"' EXIT

# A hermetic environment: nothing a caller or a hook exported leaks into a case.
unset CI_CONFIG CC_CI CI_SKIP CI_KEEP CORE_PATHS CI_INTEGRATION_GLOB TEST_BUDGET_UNIT_S TEST_BUDGET_INTEGRATION_S TEST_BUDGET_RUN_S
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

PASS=0
FAIL=0
ok() { printf '    ok   %s\n' "$1"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$1" >&2; FAIL=$((FAIL + 1)); }
case_() { printf '\n%s\n' "$1"; }
is() { # is <got> <want> <label>
  if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want [$2], got [$1]"; fi
}

# in <dir> <env…> -- <bash snippet>: source the library there, load the config, run the snippet.
lib_in() {
  local dir="$1"; shift
  (
    while [ "$1" != "--" ]; do export "${1?}"; shift; done
    shift
    cd "$dir" && bash -c ". '$LIB'; ci_load_config; $1" 2>&1
  )
}
# The variables the library sets, in one line.
dump='printf "%s|%s|%s|%s|%s|%s|%s|%s" "$CC_CI" "$CI_SKIP" "$CI_KEEP" "$CORE_PATHS" "$TEST_BUDGET_UNIT_S" "$TEST_BUDGET_INTEGRATION_S" "$TEST_BUDGET_RUN_S" "$CI_INTEGRATION_GLOB"'

# A repository whose .github/ci/config holds $2 (one assignment per line, written as given).
repo() {
  mkdir -p "$W/$1/.github/ci" "$W/$1/src/deep"
  git -C "$W/$1" init -q -b main
  printf '%s\n' "$2" > "$W/$1/.github/ci/config"
}

DEFAULT_SKIP='*.md docs/*'
DEFAULT_KEEP='src/* public/* content/* test/* tests/* e2e/* lib/* bin/* scripts/*'

case_ "(1) no config: the defaults"
mkdir -p "$W/plain"
is "$(lib_in "$W/plain" -- "$dump")" "|$DEFAULT_SKIP|$DEFAULT_KEEP|||||" "no repository, no config"
git -C "$W/plain" init -q -b main
is "$(lib_in "$W/plain" -- "$dump")" "|$DEFAULT_SKIP|$DEFAULT_KEEP|||||" "a repository with no .github/ci/config"

case_ "(2) the config's values are read"
repo full "CC_CI=1
CI_SKIP='*.md docs/* data/*'
CI_KEEP='src/* app/*'
CORE_PATHS='src/auth/* src/keys/*'
TEST_BUDGET_UNIT_S=2
TEST_BUDGET_INTEGRATION_S=20
TEST_BUDGET_RUN_S=90
CI_INTEGRATION_GLOB='test/integration/** **/*.int.test.*'"
is "$(lib_in "$W/full" -- "$dump")" "1|*.md docs/* data/*|src/* app/*|src/auth/* src/keys/*|2|20|90|test/integration/** **/*.int.test.*" "every variable"
repo part "CC_CI=1
CI_SKIP='*.md'"
is "$(lib_in "$W/part" -- "$dump")" "1|*.md|$DEFAULT_KEEP|||||" "a config that sets only some: the rest are the defaults"
repo commented "# CI_SKIP='nothing'
CC_CI=1   # the version
CI_KEEP='src/*'"
is "$(lib_in "$W/commented" -- "$dump")" "1|$DEFAULT_SKIP|src/*|||||" "comments are comments"

case_ "(3) the environment overrides the config"
is "$(lib_in "$W/full" CI_SKIP="docs/*" -- "$dump")" "1|docs/*|src/* app/*|src/auth/* src/keys/*|2|20|90|test/integration/** **/*.int.test.*" "CI_SKIP from the environment, the rest from the config"
is "$(lib_in "$W/full" CI_KEEP="lib/*" CORE_PATHS="x/*" TEST_BUDGET_RUN_S=5 -- "$dump")" "1|*.md docs/* data/*|lib/*|x/*|2|20|5|test/integration/** **/*.int.test.*" "three at once"
is "$(lib_in "$W/full" CC_CI=7 -- "$dump")" "7|*.md docs/* data/*|src/* app/*|src/auth/* src/keys/*|2|20|90|test/integration/** **/*.int.test.*" "the version marker too"
is "$(lib_in "$W/full" CI_SKIP= -- "$dump")" "1||src/* app/*|src/auth/* src/keys/*|2|20|90|test/integration/** **/*.int.test.*" "an empty value is a value: nothing is content"
is "$(lib_in "$W/plain" CI_KEEP="lib/*" -- "$dump")" "|$DEFAULT_SKIP|lib/*|||||" "over the defaults when there is no config"

case_ "(4) where the config is found"
is "$(lib_in "$W/full/src/deep" -- "$dump")" "1|*.md docs/* data/*|src/* app/*|src/auth/* src/keys/*|2|20|90|test/integration/** **/*.int.test.*" "from a folder below the repository's top"
printf "CC_CI=9\nCI_SKIP='*.txt'\n" > "$W/other-config"
is "$(lib_in "$W/full" CI_CONFIG="$W/other-config" -- "$dump")" "9|*.txt|$DEFAULT_KEEP|||||" "CI_CONFIG names another file, and the repository's own is not read"
mkdir -p "$W/norepo/.github/ci"
printf "CC_CI=3\n" > "$W/norepo/.github/ci/config"
is "$(lib_in "$W/norepo" -- "$dump")" "3|$DEFAULT_SKIP|$DEFAULT_KEEP|||||" "no repository: the working folder's .github/ci/config"

case_ "(5) a missing CI_CONFIG is an error, not a quiet default"
out="$(lib_in "$W/full" CI_CONFIG="$W/nope" -- "echo unreachable"; echo "rc=$?")"
case "$out" in *"no CI config at $W/nope"*) ok "names the missing file" ;; *) bad "message: $out" ;; esac
case "$out" in *unreachable*) bad "kept going after a missing config" ;; *) ok "stops before the caller's next line" ;; esac
(cd "$W/full" && CI_CONFIG="$W/nope" bash -c ". '$LIB'; ci_load_config" > /dev/null 2>&1); rc=$?
is "$rc" "5" "exit 5"

case_ "(6) ci_is_code: content, code, and KEEP over SKIP"
is_code() { lib_in "$W/plain" CI_SKIP="$1" CI_KEEP="$2" -- "ci_is_code '$3' && echo code || echo content"; }
S='*.md docs/*'
K='src/* test/*'
is "$(is_code "$S" "$K" README.md)" content "README.md is content"
is "$(is_code "$S" "$K" docs/guide/intro.md)" content "docs/ is content, however deep"
is "$(is_code "$S" "$K" notes/a.md)" content "*.md crosses / : Markdown in any folder"
is "$(is_code "$S" "$K" src/app.ts)" code "src/app.ts is code"
is "$(is_code "$S" "$K" package.json)" code "a file in neither list is code"
is "$(is_code "$S" "$K" LICENSE)" code "an extensionless file in neither list is code"
is "$(is_code "$S" "$K" src/content/post.md)" code "Markdown under a KEEP folder is code"
is "$(is_code "$S" "$K" test/fixtures/in.md)" code "Markdown under test/ is code"
is "$(is_code "$S" "$K" .github/workflows/ci.yml)" code "the workflow itself is code"
is "$(is_code "" "$K" README.md)" code "an empty SKIP: everything is code"
is "$(is_code "*" "" anything/at/all.bin)" content "SKIP of *: everything is content"
is "$(is_code "*" "$K" src/a.ts)" code "SKIP of * with a KEEP: the KEEP folder is still code"
is "$(is_code "$S" "$K" 'docs/my notes.md')" content "a path with a space"

case_ "(7) globs are data, not patterns for the shell"
mkdir -p "$W/stray"
: > "$W/stray/a.md"; : > "$W/stray/b.md"
is "$(lib_in "$W/stray" CI_SKIP='*.md' CI_KEEP='' -- "ci_is_code 'a.md b.md' && echo code || echo content")" content "* in a list is not expanded against the folder it runs in"
is "$(lib_in "$W/stray" CI_SKIP='*.md' CI_KEEP='*.md' -- "ci_is_code 'z.md' && echo code || echo content")" code "KEEP of *.md holds even with *.md files lying there"

case_ "(8) CI_APP_DIR and CI_MD_SKIP: empty unless the config or the environment sets them"
unset CI_APP_DIR CI_MD_SKIP
app='printf "%s|%s" "$CI_APP_DIR" "$CI_MD_SKIP"'
is "$(lib_in "$W/plain" -- "$app")" "|" "no config: both empty"
repo appcfg "CC_CI=1
CI_APP_DIR='studio'
CI_MD_SKIP='README.md NOTES.md'"
is "$(lib_in "$W/appcfg" -- "$app")" "studio|README.md NOTES.md" "both read from the config"
is "$(lib_in "$W/appcfg" CI_APP_DIR=api -- "$app")" "api|README.md NOTES.md" "CI_APP_DIR from the environment beats the config"
is "$(lib_in "$W/appcfg" CI_MD_SKIP= -- "$app")" "studio|" "an empty CI_MD_SKIP in the environment is a value"
is "$(lib_in "$W/appcfg" -- 'ci_matches README.md "$CI_MD_SKIP" && echo skipped || echo checked')" "skipped" "ci_matches finds a left-out note"
is "$(lib_in "$W/appcfg" -- 'ci_matches TASKS.md "$CI_MD_SKIP" && echo skipped || echo checked')" "checked" "and not one that is not listed"
is "$(lib_in "$W/appcfg" -- 'env | grep -c "^CI_APP_DIR=studio$"')" "1" "CI_APP_DIR is exported to the scripts it starts"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
