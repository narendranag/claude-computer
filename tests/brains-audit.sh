#!/usr/bin/env bash
# tests/brains-audit.sh — bin/brains-audit against throwaway brains: one that meets the standard, a code
# brain with no justfile, CI that runs everything, CI with change detection, a missing folder, a
# malformed TASKS.md, a hook that does not scan, a brain that is not a git repo, the summary it writes,
# CI version 1 (a paths filter as change detection, the CC_CI version, the pre-push hook on or off),
# and the exit codes.
#
# Usage: ./tests/brains-audit.sh
#
# Everything runs in a throwaway HOME, CC_HOME and CC_STATE; nothing real is read.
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

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-brains-audit-test.XXXXXX")" && pwd -P)"
. tests/home.sh
CC_STATE="$WORK/state"
HOME="$WORK/home"
export CC_STATE HOME
mkdir -p "$HOME"
unset XDG_STATE_HOME
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
check_exit() { if [ "$1" = "$2" ]; then ok "exit $2"; else bad "exit: want $1, got $2 ($(head -c 400 "$OUT" 2> /dev/null))"; fi; }
says() { if grep -qF -- "$1" "$OUT"; then ok "says: $1"; else bad "no '$1' in: $(head -c 600 "$OUT")"; fi; }
lacks() { if grep -qF -- "$1" "$OUT"; then bad "has '$1'"; else ok "no: $1"; fi; }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }

PATH="$ROOT/bin:$PATH"
OUT="$WORK/out.txt"
run() { "$@" > "$OUT" 2> "$WORK/err.txt"; }
# the audit's answer for one brain, as JSON: $1 the brain, $2 a jq filter
field() { brains-audit "$1" --json 2> /dev/null | jq -c ".[0] | $2"; }

TASKS_GOOD='# Tasks

## Now

- [ ] one thing

## Next

## Later

## Done
'
# shellcheck disable=SC2016
CI_FAST='name: ci
on:
  push:
  pull_request:
jobs:
  changes:
    runs-on: ubuntu-latest
    outputs:
      code: ${{ steps.diff.outputs.code }}
    steps:
      - run: lib/ci/ci-changes.sh
  test:
    needs: changes
    if: needs.changes.outputs.code == '"'true'"'
    runs-on: ubuntu-latest
    steps:
      - run: just test
'
CI_ALL='name: ci
on:
  push:
  pull_request:
jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - run: just test
'

# notes BRAIN_DIR: a brain with every file the standard asks of any brain, and a git repo whose hook scans
notes() {
  mkdir -p "$1"
  printf '# %s\n' "$(basename "$1")" > "$1/CLAUDE.md"
  printf '%s' "$TASKS_GOOD" > "$1/TASKS.md"
  printf '# Decisions\n' > "$1/DECISIONS.md"
  printf '# Readme\n' > "$1/README.md"
  printf '.DS_Store\n' > "$1/.gitignore"
  git init -q -b main "$1" 2> /dev/null
  mkdir -p "$1/.git/hooks"
  printf '#!/bin/sh\ngitleaks git --pre-commit --staged\n' > "$1/.git/hooks/pre-commit"
  chmod +x "$1/.git/hooks/pre-commit"
}
# code BRAIN_DIR CI_TEXT: notes, plus what a code brain asks for
code() {
  notes "$1"
  echo '{}' > "$1/package.json"
  printf 'test:\n\techo ok\n' > "$1/justfile"
  printf 'root = true\n' > "$1/.editorconfig"
  mkdir -p "$1/.github/workflows"
  printf '%s' "$2" > "$1/.github/workflows/ci.yml"
}

P="$WORK/p"
notes "$CC_HOME"
notes "$P/good"
code "$P/fastci" "$CI_FAST"
code "$P/nojust" "$CI_FAST"
rm "$P/nojust/justfile"
code "$P/slowci" "$CI_ALL"
notes "$P/badtasks"
printf '## Now\n- []x broken\n- [ ] fine\n## Next\n## Later\n## Done\n' > "$P/badtasks/TASKS.md"
notes "$P/nohook"
rm "$P/nohook/.git/hooks/pre-commit"
notes "$P/weakhook"
printf '#!/bin/sh\nexit 0\n' > "$P/weakhook/.git/hooks/pre-commit"
mkdir -p "$P/nogit"
printf '# x\n' > "$P/nogit/CLAUDE.md"
printf '%s' "$TASKS_GOOD" > "$P/nogit/TASKS.md"
printf '# d\n' > "$P/nogit/DECISIONS.md"
printf '# r\n' > "$P/nogit/README.md"
: > "$P/nogit/.gitignore"
notes "$P/pathhook"
rm "$P/pathhook/.git/hooks/pre-commit"
mkdir -p "$P/pathhook/.githooks"
printf '#!/bin/sh\ngitleaks git --pre-commit --staged\n' > "$P/pathhook/.githooks/pre-commit"
git -C "$P/pathhook" config core.hooksPath .githooks
notes "$P/bare"
rm "$P/bare/README.md" "$P/bare/.gitignore" "$P/bare/DECISIONS.md"

for n in good fastci nojust slowci badtasks nohook weakhook nogit pathhook bare; do
  printf '[[brain]]\nname = "%s"\npath = "%s"\n\n' "$n" "$P/$n" >> "$CC_HOME/brains.toml"
done
printf '[[brain]]\nname = "gone"\npath = "%s"\n' "$P/gone" >> "$CC_HOME/brains.toml"

printf '\n(1) a brain that meets the standard\n'
is "$(field good '[.ok, (.findings | length), (.not_checked | length), .kinds]')" '[true,0,0,["every"]]' "good: ok, no findings, nothing unchecked, kind every"
is "$(field claude-computer '.ok')" "true" "the instance is audited and meets it"
is "$(field fastci '[.ok, .kinds, .checks["fast-ci"].state]')" '[true,["every","code"],"pass"]' "a code brain with change detection passes, and is a code brain"
is "$(field pathhook '.checks.hook.state')" '"pass"' "a hook found through core.hooksPath passes"
is "$(field nogit '[.checks.hook.state, .ok]')" '["na",true]' "not a git repo: the hook check is n/a, not a pass or a finding"

printf '\n(2) a code brain missing a justfile\n'
is "$(field nojust '[.ok, [.findings[].check]]')" '[false,["justfile"]]' "nojust: one finding, the justfile"
run brains-audit nojust
check_exit 1 $?
says "a code brain needs a justfile"

printf '\n(3) fast CI\n'
is "$(field slowci '[.findings[] | [.check, .message]]')" '[["fast-ci","CI runs everything on every push; see the fast-CI rule"]]' "slowci: the fast-CI finding, in the standard's words"
run brains-audit slowci
check_exit 1 $?
says "see the fast-CI rule"
run brains-audit fastci
check_exit 0 $?
lacks "fast-CI"
# paths-filter also counts, and a workflow with no push or pull_request trigger is not CI
printf 'name: ci\non: [push]\njobs:\n  f:\n    steps:\n      - uses: dorny/paths-filter@v3\n' > "$P/fastci/.github/workflows/ci.yml"
is "$(field fastci '.checks["fast-ci"].state')" '"pass"' "dorny/paths-filter counts as change detection"
printf 'name: deploy\non:\n  workflow_dispatch:\njobs:\n  d:\n    steps:\n      - run: echo\n' > "$P/fastci/.github/workflows/ci.yml"
is "$(field fastci '[.checks.ci.state, .checks["fast-ci"].state]')" '["pass","na"]' "a workflow that does not run on a push has nothing to say about fast CI"
rm -r "$P/fastci/.github"
is "$(field fastci '[.checks.ci.state, .checks["fast-ci"].state]')" '["fail","na"]' "no CI workflow at all: the ci finding, fast CI n/a"
code "$P/fastci" "$CI_FAST"

printf '\n(4) a registered brain whose folder is missing\n'
is "$(field gone '[.ok, (.findings | length), (.not_checked | length)]')" '[false,1,6]' "gone: one finding, the other six checks not checked"
is "$(field gone '.findings[0].message | contains("folder is missing")')" "true" "the finding says the folder is missing"
run brains-audit gone
check_exit 1 $?
says "? tasks: not checked"
says "[findings]"

printf '\n(5) a malformed TASKS.md\n'
is "$(field badtasks '[.findings[].check]')" '["tasks"]' "badtasks: the tasks check fails"
run brains-audit badtasks
says "bad checkbox"
printf '## Now\n## Next\n' > "$P/badtasks/TASKS.md"
is "$(field badtasks '.findings[0].message')" '"TASKS.md: no ## Later section; no ## Done section"' "a missing section is named"
rm "$P/badtasks/TASKS.md"
is "$(field badtasks '.findings[0].message')" '"TASKS.md is missing"' "no TASKS.md is a finding"

printf '\n(6) the files every brain has, and the hook\n'
is "$(field bare '[.findings[].check] | sort')" '["decisions","gitignore","readme"]' "bare: DECISIONS.md, README.md and .gitignore are asked for"
is "$(field nohook '.findings[0].message | startswith("git repo with no pre-commit hook")')" "true" "a git repo with no hook is a finding"
is "$(field weakhook '.findings[0].message')" '"the pre-commit hook does not run gitleaks"' "a hook that does not scan is a finding"

printf '\n(7) the table, the exit codes and --json\n'
run brains-audit
check_exit 1 $?
says "good"
says "claude-computer"
says "[ok]"
says "fastci"
run brains-audit good claude-computer fastci
check_exit 0 $?
lacks "[findings]"
brains-audit nosuch > "$OUT" 2>&1
check_exit 5 $?
says "no brain called"
run brains-audit --bogus
check_exit 2 $?
run brains-audit --help
check_exit 0 $?
says "Exit codes"
brains-audit --json > "$OUT" 2> /dev/null
is "$(jq -r 'map(.name) | join(",")' "$OUT")" "claude-computer,good,fastci,nojust,slowci,badtasks,nohook,weakhook,nogit,pathhook,bare,gone" "--json: one object per brain, the instance first, in registry order"
is "$(jq -c '.[0] | keys' "$OUT")" '["checks","findings","kinds","name","not_checked","ok","passed","path"]' "--json: the keys of one object"

printf '\n(8) the summary\n'
S="$CC_STATE/summary/brains-audit.json"
[ -f "$S" ] && ok "a full run wrote summary/brains-audit.json" || bad "no summary at $S"
is "$(jq -c '[.schema, .name, .fresh_for]' "$S")" '["summary/1","brains-audit",86400]' "schema, name and fresh_for"
is "$(jq -c '.counts' "$S")" '{"brains":12,"ok":5,"findings":9,"not_checked":6}' "counts: brains, ok, findings, not_checked"
is "$(uv run --script -q - "$ROOT" <<'EOF'
import sys
sys.path.insert(0, sys.argv[1] + "/lib")
import contracts
print(contracts.read_summary("brains-audit").status)
EOF
)" "ok" "contracts reads it back as ok"
rm "$S"
run brains-audit good
[ ! -e "$S" ] && ok "a run over named brains writes no summary" || bad "a partial run wrote a summary"

printf '\n(9) it only reads\n'
BEFORE="$(find "$P" "$CC_HOME" -type f -exec shasum {} + | sort | shasum)"
run brains-audit
AFTER="$(find "$P" "$CC_HOME" -type f -exec shasum {} + | sort | shasum)"
is "$AFTER" "$BEFORE" "no file in any brain changed"

printf '\n(9b) CI version 1: a paths filter, CC_CI and the pre-push hook\n'
CI_PATHS='name: ci
on:
  push:
    branches: [main]
    paths:
      - "**"
      - "!**/*.md"
  pull_request:
    paths:
      - "**"
      - "!**/*.md"
jobs:
  check:
    runs-on: ubuntu-latest
    steps:
      - run: just test
'
CI_PATHS_IGNORE='name: ci
on:
  push:
    paths-ignore:
      - "**.md"
jobs:
  check:
    runs-on: ubuntu-latest
    steps:
      - run: just test
'
CI_PATHS_IN_JOB='name: ci
on:
  push:
jobs:
  check:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/upload-artifact@v4
        with:
          paths: dist
'
code "$P/pathsci" "$CI_PATHS"
code "$P/ignoreci" "$CI_PATHS_IGNORE"
code "$P/jobpaths" "$CI_PATHS_IN_JOB"
code "$P/ver1" "$CI_PATHS"
mkdir -p "$P/ver1/.github/ci"
printf '# the CI files\nCC_CI=1\nCI_SKIP='"'"'*.md'"'"'\n' > "$P/ver1/.github/ci/config"
code "$P/ver12" "$CI_PATHS"
mkdir -p "$P/ver12/.github/ci"
printf 'CC_CI="12"\n' > "$P/ver12/.github/ci/config"
code "$P/vernone" "$CI_PATHS"
mkdir -p "$P/vernone/.github/ci"
printf "CI_SKIP='*.md'\n# CC_CI=7 is only a comment\n" > "$P/vernone/.github/ci/config"
code "$P/pponoff" "$CI_PATHS"
mkdir -p "$P/pponoff/.githooks"
printf '#!/bin/sh\nexit 0\n' > "$P/pponoff/.githooks/pre-push"
chmod +x "$P/pponoff/.githooks/pre-push"
code "$P/ppon" "$CI_PATHS"
mkdir -p "$P/ppon/.githooks"
printf '#!/bin/sh\nexit 0\n' > "$P/ppon/.githooks/pre-push"
chmod +x "$P/ppon/.githooks/pre-push"
printf '#!/bin/sh\ngitleaks git --pre-commit --staged\n' > "$P/ppon/.githooks/pre-commit"
git -C "$P/ppon" config core.hooksPath .githooks
for n in pathsci ignoreci jobpaths ver1 ver12 vernone pponoff ppon; do
  printf '[[brain]]\nname = "%s"\npath = "%s"\n\n' "$n" "$P/$n" >> "$CC_HOME/brains.toml"
done
is "$(field pathsci '[.ok, .checks["fast-ci"].state]')" '[true,"pass"]' "a paths filter on push and pull_request is change detection"
is "$(field ignoreci '.checks["fast-ci"].state')" '"pass"' "paths-ignore is change detection too"
is "$(field jobpaths '[.findings[] | [.check, .message]]')" '[["fast-ci","CI runs everything on every push; see the fast-CI rule"]]' "a paths key under jobs: is not a filter on the workflow's triggers"
is "$(field ver1 '.checks["ci-version"]')" '{"state":"pass","note":"CC_CI=1"}' "CC_CI=1 in .github/ci/config is the project's CI version"
is "$(field ver12 '.checks["ci-version"].note')" '"CC_CI=12"' "a quoted CC_CI is read, and two digits"
is "$(field vernone '.checks["ci-version"]')" '{"state":"na","note":"no CI version"}' "a config with no CC_CI line (a comment does not count): no CI version"
is "$(field pathsci '.checks["ci-version"]')" '{"state":"na","note":"no CI version"}' "no config at all: no CI version"
is "$(field vernone '[.ok, (.findings | length)]')" '[true,0]' "no CI version is reported, not a finding: ci-sync comes later"
is "$(field good '.checks | has("ci-version")')" "false" "a brain that is not code has no CI version to report"
is "$(field pponoff '[.checks["pre-push"].state, .findings[0].check, .findings[0].message]')" '["fail","pre-push","the pre-push hook is in .githooks/ but git does not run it; run: git config core.hooksPath .githooks"]' "a pre-push hook in the repo that core.hooksPath does not name is a finding"
is "$(field ppon '[.ok, .checks["pre-push"].state]')" '[true,"pass"]' "core.hooksPath naming the folder with pre-push: on"
is "$(field pathsci '.checks["pre-push"].state')" '"na"' "a project with no pre-push hook yet has nothing to be on"
run brains-audit ver1 pponoff
check_exit 1 $?
says "ci-version: CC_CI=1"
says "pre-push: the pre-push hook is in .githooks/ but git does not run it"

printf '\n(9c) behind the product'"'"'s CI version: run ci-sync\n'
# lib/ci/VERSION is 1 here: a project at CC_CI=0 is behind it, one at 1 or above is not
code "$P/behind" "$CI_PATHS"
mkdir -p "$P/behind/.github/ci"
printf 'CC_CI=0\n' > "$P/behind/.github/ci/config"
printf '[[brain]]\nname = "behind"\npath = "%s"\n\n' "$P/behind" >> "$CC_HOME/brains.toml"
is "$(field behind '[.ok, .checks["ci-version"]]')" "[false,{\"state\":\"fail\",\"note\":\"behind (0 < 1): run ci-sync $P/behind\"}]" "CC_CI=0 against version 1: a finding that says what to run"
is "$(field behind '[.findings[] | [.check, .message]]')" "[[\"ci-version\",\"behind (0 < 1): run ci-sync $P/behind\"]]" "it is the brain's only finding"
is "$(field ver12 '[.ok, .checks["ci-version"].state]')" '[true,"pass"]' "a project ahead of the product is not behind"
run brains-audit behind
check_exit 1 $?
says "- ci-version: behind (0 < 1): run ci-sync $P/behind"
lacks ". ci-version:"
run brains-audit vernone
check_exit 0 $?
says "ci-version: no CI version: run ci-sync $P/vernone"

printf '\n(10) a broken registry\n'
printf '[[brain]]\nname = "good"\npath = "relative/path"\n' > "$CC_HOME/brains.toml"
run brains-audit claude-computer
check_exit 1 $?
says_err() { if grep -qF -- "$1" "$WORK/err.txt"; then ok "stderr says: $1"; else bad "no '$1' on stderr: $(head -c 300 "$WORK/err.txt")"; fi; }
says_err "brains.toml is broken"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
