#!/usr/bin/env bash
# tests/bye-check.sh — bin/bye-check: is this brain safe to close?
#
# Usage: ./tests/bye-check.sh
#
# Everything runs in throwaway repos (each with a local bare repo as its origin), a throwaway CC_HOME
# and a throwaway CC_STATE; no network, nothing outside the temp folders.
#
# Cases: (1) clean · (2) uncommitted changes · (3) unpushed commits · (4) a stash · (5) a branch with no
# upstream, and a repo with no remote · (6) nested repos: found, dirty ones reported, dot folders,
# node_modules, linked worktrees and anything deeper than three folders skipped · (7) TASKS.md: a missing
# file, open items with no Resume line, a Resume line, nothing open, a done Resume line, an unreadable
# section · (8) --json: the fields, landed in its three states, the brain's registered name · (9) --save
# writes $CC_STATE/bye/<brain>.json and only with --json · (10) usage: not a repo, not a folder, a bad flag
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
command -v git > /dev/null || { echo "git is required" >&2; exit 1; }

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-bye-test.XXXXXX")" && pwd -P)"
. tests/home.sh
CC_STATE="$WORK/state"
export CC_STATE
unset XDG_STATE_HOME
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT

# No user config, no prompts: the repos are made with a fixed name and no signing.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.test

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
banner() { printf '\n%s\n' "== $1"; }
check_exit() { if [ "$1" = "$2" ]; then ok "exit $2"; else bad "exit: want $1, got $2 ($(head -c 400 "$OUT" 2> /dev/null))"; fi; }
says() { if grep -qF -- "$1" "$OUT"; then ok "says: $1"; else bad "no '$1' in: $(head -c 400 "$OUT")"; fi; }
lacks() { if grep -qF -- "$1" "$OUT"; then bad "has '$1'"; else ok "no: $1"; fi; }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }

PATH="$ROOT/bin:$PATH"
OUT="$WORK/out.txt"
run() { "$@" > "$OUT" 2>&1; }

# mkrepo <name>: a repo at $WORK/<name> with TASKS.md (a Resume line), pushed to a local bare origin.
mkrepo() {
  git init -q --bare "$WORK/$1.git"
  git init -q -b main "$WORK/$1"
  printf '# Tasks\n\n## Now\n\n- [ ] **Resume here:** finish a.txt\n\n## Done\n' > "$WORK/$1/TASKS.md"
  git -C "$WORK/$1" add TASKS.md
  git -C "$WORK/$1" commit -q -m "init"
  git -C "$WORK/$1" remote add origin "$WORK/$1.git"
  git -C "$WORK/$1" push -q -u origin main
}
commit() { # commit <repo> <file>: a new commit
  printf 'x\n' >> "$1/$2"
  git -C "$1" add "$2"
  git -C "$1" commit -q -m "change $2"
}

banner "(1) clean"
mkrepo clean
run bye-check "$WORK/clean"
check_exit 0 "$?"
says "clean:"
run bye-check --json "$WORK/clean"
check_exit 0 "$?"
is "$(jq -r '.ok, .landed, .resume' "$OUT" | paste -sd ' ' -)" "true pushed finish a.txt" "json: ok, pushed, the Resume text"
is "$(jq -c '[.uncommitted, .unpushed, .stashes, .no_upstream, .nested]' "$OUT")" '[0,0,0,0,[]]' "json: every count is zero"

banner "(2) uncommitted changes"
mkrepo dirty
printf 'x\n' > "$WORK/dirty/new.txt"
run bye-check "$WORK/dirty"
check_exit 1 "$?"
says "1 uncommitted change(s)"
run bye-check --json "$WORK/dirty"
is "$(jq -r '.landed, .uncommitted' "$OUT" | paste -sd ' ' -)" "pending 1" "json: pending, one change"
mkdir "$WORK/dirty/sub"
run bye-check "$WORK/dirty/sub"
check_exit 1 "$?"
says "1 uncommitted change(s)"

banner "(3) unpushed commits"
mkrepo ahead
commit "$WORK/ahead" a.txt
commit "$WORK/ahead" b.txt
run bye-check "$WORK/ahead"
check_exit 1 "$?"
says "2 commit(s) ahead of origin/main"
run bye-check --json "$WORK/ahead"
is "$(jq -r '.landed, .unpushed' "$OUT" | paste -sd ' ' -)" "committed 2" "json: committed, two unpushed"
git -C "$WORK/ahead" push -q
run bye-check "$WORK/ahead"
check_exit 0 "$?"

banner "(4) a stash"
mkrepo stash
printf 'x\n' > "$WORK/stash/s.txt"
git -C "$WORK/stash" add s.txt
git -C "$WORK/stash" stash -q
run bye-check "$WORK/stash"
check_exit 1 "$?"
says "1 stash(es)"
run bye-check --json "$WORK/stash"
is "$(jq -r '.landed, .stashes' "$OUT" | paste -sd ' ' -)" "committed 1" "json: committed, one stash"

banner "(5) no upstream, no remote"
mkrepo noup
git -C "$WORK/noup" checkout -q -b topic
run bye-check "$WORK/noup"
check_exit 1 "$?"
says "branch topic has no upstream"
says "push -u origin topic"
run bye-check --json "$WORK/noup"
is "$(jq -r '.landed, .no_upstream' "$OUT" | paste -sd ' ' -)" "committed 1" "json: committed, one branch with no upstream"
git init -q -b main "$WORK/local"
printf '## Now\n' > "$WORK/local/TASKS.md"
git -C "$WORK/local" add TASKS.md
git -C "$WORK/local" commit -q -m init
run bye-check "$WORK/local"
check_exit 1 "$?"
says "no remote (origin)"

banner "(6) nested repos"
mkrepo outer
mkdir -p "$WORK/outer/clients/acme" "$WORK/outer/.hidden/x" "$WORK/outer/node_modules/pkg" "$WORK/outer/a/b/c/d"
for r in clients/acme .hidden/x node_modules/pkg a/b/c/d; do
  git init -q -b main "$WORK/outer/$r"
  printf 'x\n' > "$WORK/outer/$r/f.txt"
done
# a linked worktree has a .git file, not a folder: not a repo of its own
git -C "$WORK/outer" worktree add -q "$WORK/outer/wt" -b wtbranch
printf 'x\n' > "$WORK/outer/wt/untracked.txt"
printf 'clients/acme/\nwt/\n.hidden/\nnode_modules/\na/\n' > "$WORK/outer/.gitignore"
git -C "$WORK/outer" add .gitignore
git -C "$WORK/outer" commit -q -m ignore
git -C "$WORK/outer" push -q
run bye-check "$WORK/outer"
check_exit 1 "$?"
says "clients/acme: 1 uncommitted change(s)"
lacks ".hidden"
lacks "node_modules"
lacks "a/b/c/d"
lacks "wt: "
run bye-check --json "$WORK/outer"
is "$(jq -r '.nested | map(.path) | join(",")' "$OUT")" "clients/acme" "json: one nested repo"
is "$(jq -r '.landed, .uncommitted' "$OUT" | paste -sd ' ' -)" "pending 0" "json: the top is clean but a nested repo is pending"

banner "(7) TASKS.md"
mkrepo tasks
rm "$WORK/tasks/TASKS.md"
git -C "$WORK/tasks" commit -q -am "no tasks"
git -C "$WORK/tasks" push -q
run bye-check "$WORK/tasks"
check_exit 1 "$?"
says "TASKS.md: missing"
printf '## Now\n\n- [ ] write the release notes\n\n## Next\n' > "$WORK/tasks/TASKS.md"
git -C "$WORK/tasks" add TASKS.md
git -C "$WORK/tasks" commit -q -m "open items, no resume"
git -C "$WORK/tasks" push -q
run bye-check "$WORK/tasks"
check_exit 1 "$?"
says "no \`- [ ] **Resume here:** …\` line"
run bye-check --json "$WORK/tasks"
is "$(jq -r '.resume' "$OUT")" "null" "json: no Resume line is null"
printf '## Now\n\n- [ ] **Resume here:** edit lib/x.py, then run the tests\n- [ ] write the release notes\n' > "$WORK/tasks/TASKS.md"
git -C "$WORK/tasks" commit -q -am "resume"
git -C "$WORK/tasks" push -q
run bye-check --json "$WORK/tasks"
check_exit 0 "$?"
is "$(jq -r '.resume' "$OUT")" "edit lib/x.py, then run the tests" "json: the Resume text"
printf '## Now\n\n## Next\n\n- [ ] later thing\n' > "$WORK/tasks/TASKS.md"
git -C "$WORK/tasks" commit -q -am "nothing open now"
git -C "$WORK/tasks" push -q
run bye-check "$WORK/tasks"
check_exit 0 "$?"
printf '## Now\n\n- [x] **Resume here:** old\n- [ ] still open\n' > "$WORK/tasks/TASKS.md"
git -C "$WORK/tasks" commit -q -am "stale resume"
git -C "$WORK/tasks" push -q
run bye-check "$WORK/tasks"
check_exit 1 "$?"
says "no \`- [ ] **Resume here:** …\` line"
printf '## Now\n- [ ] **resume here** lower case, no colon\n' > "$WORK/tasks/TASKS.md"
git -C "$WORK/tasks" commit -q -am "case"
git -C "$WORK/tasks" push -q
run bye-check "$WORK/tasks"
check_exit 0 "$?"
printf '\xff\xfe not utf-8\n' > "$WORK/tasks/TASKS.md"
git -C "$WORK/tasks" commit -q -am "binary"
git -C "$WORK/tasks" push -q
run bye-check "$WORK/tasks"
check_exit 1 "$?"
says "TASKS.md: broken"

banner "(8) the brain's name"
mkrepo reg
printf '[[brain]]\nname = "my-site"\npath = "%s"\n' "$WORK/reg" > "$CC_HOME/brains.toml"
run bye-check --json "$WORK/reg"
is "$(jq -r .brain "$OUT")" "my-site" "a registered brain is named as registered"
is "$(jq -r .path "$OUT")" "$WORK/reg" "the path is the repo's top"
run bye-check --json "$WORK/clean"
is "$(jq -r .brain "$OUT")" "clean" "an unregistered folder is named by its folder"
is "$(jq -r '.checked_at | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T")' "$OUT")" "true" "checked_at is a time"

banner "(9) --json --save"
rm -rf "$CC_STATE"
run bye-check --json --save "$WORK/reg"
check_exit 0 "$?"
if [ -f "$CC_STATE/bye/my-site.json" ]; then ok "wrote \$CC_STATE/bye/my-site.json"; else bad "no \$CC_STATE/bye/my-site.json"; fi
is "$(jq -r '.brain, .ok' "$CC_STATE/bye/my-site.json" | paste -sd ' ' -)" "my-site true" "the saved file is the output"
commit "$WORK/reg" z.txt
run bye-check --json --save "$WORK/reg"
check_exit 1 "$?"
is "$(jq -r '.landed' "$CC_STATE/bye/my-site.json")" "committed" "a second save overwrites the first"
is "$(find "$CC_STATE" -type f | wc -l | tr -d ' ')" "1" "one file per brain"
rm -rf "$CC_STATE"
run bye-check --json "$WORK/reg"
if [ -e "$CC_STATE" ]; then bad "--json alone wrote state"; else ok "--json alone writes nothing"; fi
git -C "$WORK/reg" status --porcelain > "$WORK/porcelain.txt"
if [ -s "$WORK/porcelain.txt" ]; then bad "bye-check changed the repo: $(head -c 200 "$WORK/porcelain.txt")"; else ok "the repo is as it was"; fi

banner "(10) usage"
mkdir "$WORK/plain"
run bye-check "$WORK/plain"
check_exit 2 "$?"
says "not a git repo"
run bye-check "$WORK/missing"
check_exit 2 "$?"
run bye-check --save "$WORK/reg"
check_exit 2 "$?"
run bye-check --nonsense
check_exit 2 "$?"
run bye-check --help
check_exit 0 "$?"
says "Exit codes: 0 clean"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
