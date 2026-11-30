#!/usr/bin/env bash
# tests/ci-green.sh — lib/ci/ci-green.sh, the deploy gate, in throwaway git repos with a bare "origin".
#
# Usage: ./tests/ci-green.sh
#
# Offline: `gh` is a stub that runs the script's own --jq filter over the JSON in $GH_RUNS (the successful ci
# runs on main, newest first, each {headSha, event}), as `gh run list --json headSha,event --jq …` would, so
# the filter is exercised, not just its arguments.
# Cases: (1) a dirty tree is refused with --clean only · (2) HEAD must be origin/main (ahead, behind) ·
# (3) HEAD green passes · (4) content since the green commit passes, and the nearest green commit is the base ·
# (5) code since it refuses and prints the command that starts a run · (6) a pull request's run doesn't count,
# a by-hand run does · (7) a rename out of code, a deleted code file, Markdown under src/ refuse · (8) no green
# ancestor refuses; gh failing, gh missing and no origin cannot vouch · (9) what it asks gh for · (10) bad
# arguments · (11) the config is the one definition of content
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile.
# SC2016: the single quotes in a message are text.
# shellcheck disable=SC2016
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/lib/ci/ci-green.sh"
[ -x "$SCRIPT" ] || { echo "tests/ci-green.sh: $SCRIPT is not executable" >&2; exit 1; }
command -v jq > /dev/null || { echo "tests/ci-green.sh: needs jq" >&2; exit 1; }

# shellcheck source=tests/home.sh
. "$(dirname "$0")/home.sh"
W="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-cigreen-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$W" "$CC_HOME"' EXIT

PASS=0
FAIL=0
ok() { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }

mkdir -p "$W/bin"
cat > "$W/bin/gh" <<'EOF'
#!/bin/sh
echo "$*" >> "${GH_LOG:-/dev/null}"
[ -z "${GH_FAIL:-}" ] || exit 1
jqf=""; while [ $# -gt 0 ]; do [ "$1" = --jq ] && jqf="$2"; shift; done
jq -r "$jqf" < "${GH_RUNS:-/dev/null}"
EOF
chmod +x "$W/bin/gh"

unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES
unset CI_CONFIG CI_SKIP CI_KEEP CI_WORKFLOW GITHUB_REPOSITORY GH_FAIL GH_LOG
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

R=""
n=0
# A clone on main, in step with a bare origin, whose first commit is app code, Markdown and docs.
fresh() {
  n=$((n + 1)); R="$W/c$n"
  git init -q --bare -b main "$W/o$n.git"
  git clone -q "$W/o$n.git" "$R" 2> /dev/null
  git -C "$R" checkout -q -b main 2> /dev/null || true
  commit base app.ts README.md docs/guide.md
  git -C "$R" push -q origin main 2> /dev/null
}
commit() {
  local msg="$1" f; shift
  for f in "$@"; do mkdir -p "$R/$(dirname "$f")"; echo "$msg" >> "$R/$f"; done
  git -C "$R" add -A && git -C "$R" commit -q -m "$msg"
}
push() { git -C "$R" push -q origin main 2> /dev/null; }
head_() { git -C "$R" rev-parse HEAD; }
# runs <event> <sha>…: the stub's list, one entry per sha, all of that event.
runs() {
  local ev="$1" s sep="" out="["; shift
  for s in "$@"; do out="$out$sep{\"headSha\":\"$s\",\"event\":\"$ev\"}"; sep=","; done
  printf '%s]' "$out"
}
# run [args…]: exit code of the script in $R, its output in $W/log.
run() { (cd "$R" && PATH="$W/bin:$PATH" "$SCRIPT" "$@" > "$W/log" 2>&1); }
want() { # want <name> <exit> [text the output has] — runs with $ARGS
  local rc=0
  # shellcheck disable=SC2086
  run ${ARGS:-} || rc=$?
  if [ "$rc" != "$2" ]; then bad "$1: want exit $2, got $rc ($(tr '\n' ' ' < "$W/log"))"; return; fi
  if [ -n "${3:-}" ] && ! grep -qF -- "$3" "$W/log"; then bad "$1: output lacks '$3' ($(tr '\n' ' ' < "$W/log"))"; return; fi
  ok "$1: exit $2${3:+, says '$3'}"
}
export GH_RUNS="$W/runs.json"

echo "(1) a dirty tree: refused with --clean, otherwise the gate judges the commit"
fresh; runs push "$(head_)" > "$GH_RUNS"
ARGS="--clean" want "clean and green (control)" 0 "CI passed on"
echo wip >> "$R/app.ts"
ARGS="--clean" want "an edited file" 1 "uncommitted"
want "an edited file, no --clean: the commit is what counts" 0 "CI passed on"
git -C "$R" checkout -q -- app.ts; echo new > "$R/untracked.txt"
ARGS="--clean" want "an untracked file" 1 "uncommitted"

echo "(2) HEAD must be origin/main"
fresh; runs push "$(head_)" > "$GH_RUNS"; commit local-only TASKS.md
want "a local commit that is not pushed" 1 "is not origin/main"
fresh; runs push "$(head_)" > "$GH_RUNS"
git clone -q "$W/o$n.git" "$W/other$n" 2> /dev/null; ( cd "$W/other$n" && echo x >> app.ts && git add -A && git commit -q -m remote && git push -q origin main 2> /dev/null )
want "behind origin/main (the script fetches first)" 1 "is not origin/main"
fresh; git -C "$R" checkout -q -b topic; runs push "$(head_)" > "$GH_RUNS"
want "a topic branch at origin/main's own commit" 0
commit topic-only app.ts
want "a topic branch one commit past origin/main" 1 "is not origin/main"

echo "(3) HEAD has a green run"
fresh; G="$(head_)"; runs push "$G" > "$GH_RUNS"
want "HEAD green" 0 "CI passed on $(printf '%.9s' "$G")"

echo "(4) only content since a green commit"
fresh; G="$(head_)"; runs push "$G" > "$GH_RUNS"; commit notes TASKS.md docs/new.md README.md; push
want "Markdown and docs/" 0 "only content since (1 commits)"
commit more notes/a.md; push
want "a second content commit" 0 "only content since (2 commits)"
# the nearest green commit is the base, not an older one
fresh; G1="$(head_)"; commit code app.ts; push; G2="$(head_)"; commit notes TASKS.md; push
runs push "$G2" "$G1" > "$GH_RUNS"
want "the newer green commit is the base: code before it doesn't count" 0 "only content since (1 commits)"
runs push "$G1" "$G2" > "$GH_RUNS"
want "the same answer with the runs listed the other way round" 0 "only content since (1 commits)"
runs push "$G1" > "$GH_RUNS"
want "the older green commit as the only base: the code after it counts" 1 "app.ts changed"

echo "(5) code since the green commit"
fresh; G="$(head_)"; runs push "$G" > "$GH_RUNS"; commit code app.ts; push
want "app.ts changed" 1 "gh workflow run ci.yml --ref main"
fresh; G="$(head_)"; runs push "$G" > "$GH_RUNS"; commit mixed README.md package.json; push
want "notes and package.json" 1 "package.json changed since the last green commit $(printf '%.9s' "$G")"
fresh; G="$(head_)"; runs push "$G" > "$GH_RUNS"; commit wf .github/workflows/ci.yml; push
want "the workflow itself" 1 ".github/workflows/ci.yml changed"
fresh; G="$(head_)"; runs push "$G" > "$GH_RUNS"; commit data data/export.csv; push
want "a file that is neither Markdown nor docs/" 1 "data/export.csv changed"
fresh; G="$(head_)"; runs push "$G" > "$GH_RUNS"; commit red app.ts; commit notes TASKS.md; push
want "a red code commit, then notes: the notes don't launder it" 1 "app.ts changed"

echo "(6) which runs count"
fresh; G="$(head_)"; runs pull_request "$G" > "$GH_RUNS"
want "a pull request's green run on HEAD" 1 "no successful ci run on main"
runs workflow_dispatch "$G" > "$GH_RUNS"
want "a run started by hand" 0 "CI passed on"
runs schedule "$G" > "$GH_RUNS"
want "a scheduled run is not a push or a by-hand run" 1 "no successful ci run on main"
printf '[{"headSha":"%s","event":"pull_request"},{"headSha":"%s","event":"push"}]' "$G" "$G" > "$GH_RUNS"
want "a pull request's run beside a push run of the same commit" 0 "CI passed on"
fresh; G="$(head_)"; commit code app.ts; push
printf '[{"headSha":"%s","event":"pull_request"},{"headSha":"%s","event":"push"}]' "$(head_)" "$G" > "$GH_RUNS"
want "a pull request's run of the code commit doesn't vouch for it" 1 "app.ts changed"

echo "(7) what counts as code however it is spelled"
fresh; G="$(head_)"; runs push "$G" > "$GH_RUNS"; git -C "$R" mv app.ts moved.md && git -C "$R" commit -q -m rename; push
want "code renamed to Markdown" 1 "app.ts changed"
fresh; G="$(head_)"; runs push "$G" > "$GH_RUNS"; git -C "$R" rm -q app.ts && git -C "$R" commit -q -m delete; push
want "code deleted" 1 "app.ts changed"
fresh; G="$(head_)"; runs push "$G" > "$GH_RUNS"; commit md-in-src src/content/post.md; push
want "Markdown under src/" 1 "src/content/post.md changed"
fresh; G="$(head_)"; runs push "$G" > "$GH_RUNS"; commit md-in-test test/fixtures/in.md; push
want "Markdown under test/" 1 "test/fixtures/in.md changed"

echo "(8) nothing to vouch with"
fresh; G="$(head_)"; commit notes TASKS.md; push
runs push > "$GH_RUNS"
want "no green run at all" 1 "no successful ci run on main"
want "and it says how to start one" 1 "gh workflow run ci.yml --ref main"
runs push "0000000000000000000000000000000000000000" > "$GH_RUNS"
want "a green sha that is not an ancestor" 1 "no successful ci run on main"
export GH_FAIL=1
want "gh failing: not a refusal on the merits, it cannot ask" 3 "gh failed"
unset GH_FAIL
mkdir -p "$W/nogh"
for t in git dirname basename sed cat; do ln -sf "$(command -v "$t")" "$W/nogh/$t"; done
rc=0; (cd "$R" && PATH="$W/nogh" "$BASH" "$SCRIPT" > "$W/log" 2>&1) || rc=$?
if [ "$rc" = 3 ] && grep -q 'gh is not installed' "$W/log"; then ok "gh missing: exit 3"; else bad "gh missing: exit $rc ($(tr '\n' ' ' < "$W/log"))"; fi
runs push "$(head_)" > "$GH_RUNS"
git -C "$R" remote remove origin
want "no origin to fetch main from" 1 "cannot fetch origin/main"

echo "(9) what it asks gh for"
fresh; G="$(head_)"; runs push "$G" > "$GH_RUNS"; : > "$W/ghlog"; export GH_LOG="$W/ghlog"
run
for a in "--workflow ci.yml" "--branch main" "--status success" "--json headSha,event"; do
  if grep -qF -- "$a" "$W/ghlog"; then ok "gh run list has: $a"; else bad "gh run list lacks '$a' (asked: $(cat "$W/ghlog"))"; fi
done
if grep -qF -- "--repo" "$W/ghlog"; then bad "no --repo unless GITHUB_REPOSITORY is set"; else ok "no --repo by default"; fi
: > "$W/ghlog"
(cd "$R" && PATH="$W/bin:$PATH" GITHUB_REPOSITORY=owner/name CI_WORKFLOW=build.yml "$SCRIPT" > "$W/log" 2>&1)
for a in "--repo owner/name" "--workflow build.yml"; do
  if grep -qF -- "$a" "$W/ghlog"; then ok "gh run list has: $a"; else bad "gh run list lacks '$a' (asked: $(cat "$W/ghlog"))"; fi
done
unset GH_LOG
fresh; runs push > "$GH_RUNS"
(cd "$R" && PATH="$W/bin:$PATH" CI_WORKFLOW=build.yml "$SCRIPT" > "$W/log" 2>&1)
if grep -qF "gh workflow run build.yml --ref main" "$W/log"; then ok "the start command names the workflow"; else bad "start command: $(cat "$W/log")"; fi

echo "(10) bad arguments"
fresh; runs push "$(head_)" > "$GH_RUNS"
ARGS="--nope" want "an unknown option" 2 "unknown option"
ARGS="HEAD" want "a commit argument: the gate judges HEAD only" 2 "no arguments"
ARGS="--help" want "--help" 0 "Exit codes"

echo "(11) the config is the one definition of content"
fresh; G="$(head_)"; runs push "$G" > "$GH_RUNS"; commit data data/export.csv; push
printf "CI_SKIP='*.md docs/* data/*'\nCI_KEEP='src/*'\nCC_CI=1\n" > "$W/cfg-data"
(cd "$R" && PATH="$W/bin:$PATH" CI_CONFIG="$W/cfg-data" "$SCRIPT" > "$W/log" 2>&1); rc=$?
if [ "$rc" = 0 ] && grep -q 'only content since' "$W/log"; then ok "CI_CONFIG makes data/ content: passes"; else bad "data/ as content: exit $rc ($(tr '\n' ' ' < "$W/log"))"; fi
mkdir -p "$R/.github/ci"; printf "CI_SKIP='*.md docs/* data/*'\n" > "$R/.github/ci/config"
git -C "$R" add -A; git -C "$R" commit -q -m "config" ; push
runs push "$G" > "$GH_RUNS"
want "the repository's own .github/ci/config, once it is itself a change since the green commit" 1 ".github/ci/config changed"
G2="$(head_)"; runs push "$G2" > "$GH_RUNS"; commit data data/more.csv; push
want "a green commit that carries the config: data/ is content" 0 "only content since"
(cd "$R" && PATH="$W/bin:$PATH" CI_SKIP='*.md' "$SCRIPT" > "$W/log" 2>&1); rc=$?
if [ "$rc" = 1 ] && grep -q 'data/more.csv changed' "$W/log"; then ok "the environment overrides the config"; else bad "env override: exit $rc ($(tr '\n' ' ' < "$W/log"))"; fi
(cd "$R" && PATH="$W/bin:$PATH" CI_CONFIG="$W/nope" "$SCRIPT" > "$W/log" 2>&1); rc=$?
if [ "$rc" = 5 ]; then ok "a CI_CONFIG that is not there: exit 5"; else bad "missing config: exit $rc"; fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
