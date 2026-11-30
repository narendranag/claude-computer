#!/usr/bin/env bash
# tests/ci-changes.sh — lib/ci/ci-changes.sh against throwaway git repos and a stub gh. (The deploy
# gate, lib/ci/ci-green.sh, has its own test: tests/ci-green.sh.)
#
# Usage: ./tests/ci-changes.sh
#
# The gh stub answers `gh run list` from a file of "<sha> <status> <conclusion>" lines
# ($STUB_RUNS, newest first) and runs the caller's real --jq expression over that data with jq,
# so the filters in the scripts are exercised, not just their arguments. git is real. Nothing
# reaches the network.
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHANGES="$ROOT/lib/ci/ci-changes.sh"
[ -x "$CHANGES" ] || { echo "lib/ci/ci-changes.sh is not executable" >&2; exit 1; }
command -v jq >/dev/null || { echo "jq is required" >&2; exit 1; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/cc-ci-changes-test.XXXXXX")"
. "$(dirname "$0")/home.sh"
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT
STUBS="$WORK/stubs"
mkdir -p "$STUBS"
export STUB_RUNS="$WORK/runs" STUB_LOG="$WORK/gh.log"

cat > "$STUBS/gh" <<'EOF'
#!/usr/bin/env bash
# Stub: only `gh run list`. Flags used: --status success, --commit SHA, --limit N, --jq EXPR.
echo "gh $*" >> "$STUB_LOG"
[ -z "${STUB_GH_FAIL:-}" ] || { echo "gh: simulated failure" >&2; exit 1; }
[ "$1 $2" = "run list" ] || { echo "stub gh: unexpected: $*" >&2; exit 9; }
shift 2
status="" commit="" branch="" expr="."
while [ $# -gt 0 ]; do
  case "$1" in
    --status) status="$2"; shift ;;
    --commit) commit="$2"; shift ;;
    --jq) expr="$2"; shift ;;
    --branch) branch="$2"; shift ;;
    --repo | --workflow | --limit | --json) shift ;;
  esac
  shift
done
touch "$STUB_RUNS"
# A fourth column names the run's branch; a line without one matches any branch.
awk -v st="$status" -v c="$commit" -v b="$branch" '
  { if (c != "" && $1 != c) next
    if (b != "" && NF >= 4 && $4 != b) next
    if (st == "success" && !($2 == "completed" && $3 == "success")) next
    print }' "$STUB_RUNS" |
  jq -R -s 'split("\n") | map(select(length > 0) | split(" ")
    | {headSha: .[0], status: .[1], conclusion: (.[2] // "")})' | jq -r "$expr"
EOF
chmod +x "$STUBS/gh"
export PATH="$STUBS:$PATH"

# A hermetic git, with nothing inherited from a hook that may be running us.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES
unset GITHUB_OUTPUT GITHUB_REPOSITORY CI_SKIP CI_KEEP CI_CONFIG CC_CI CI_WORKFLOW CI_LIMIT EVENT BRANCH BASE_BRANCH STUB_GH_FAIL
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com

PASS=0
FAIL=0
ok() { printf '    ok   %s\n' "$1"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$1" >&2; FAIL=$((FAIL + 1)); }
case_() { printf '\n%s\n' "$1"; }

REPO="$WORK/repo"
git init -q -b main "$REPO"
g() { git -C "$REPO" "$@"; }

# commit "<message>" <path>…: write each path (creating folders), commit; sets $C to the new sha.
commit() {
  local msg="$1" p
  shift
  for p in "$@"; do
    mkdir -p "$REPO/$(dirname "$p")"
    printf '%s\n' "$msg" >> "$REPO/$p"
  done
  g add -A
  g commit -q -m "$msg"
  C="$(g rev-parse HEAD)"
}

# Run ci-changes in the repo as CI would; sets $OUT (its output file) and $LOG (what it said).
OUTFILE="$WORK/github-output"
changes() {
  : > "$OUTFILE"
  LOG="$(cd "$REPO" && GITHUB_OUTPUT="$OUTFILE" "$CHANGES" 2>&1)"
  OUT="$(cat "$OUTFILE")"
}
expect_code() { # <true|false> <label>
  if [ "$OUT" = "code=$1" ]; then ok "$2"; else bad "$2 (got '$OUT': $LOG)"; fi
}
mark_green() { printf '%s completed success\n' "$1" >> "$STUB_RUNS"; }
reset_runs() { : > "$STUB_RUNS"; : > "$STUB_LOG"; }

export BRANCH=feature EVENT=push

# History: A (code) ← B (notes) ← C (notes).
commit "a" bin/tool README.md
A=$C
commit "b" docs/guide.md
B=$C
commit "c" TASKS.md
HEAD_NOTES=$C

case_ "(1) a green ancestor and only notes changed since: code jobs skipped"
reset_runs; mark_green "$A"
changes; expect_code false "code=false"
case "$LOG" in *"since ${A:0:9}"*) ok "says which commit it compared with" ;; *) bad "log does not name the base: $LOG" ;; esac
if grep -q -- '--branch feature' "$STUB_LOG" && grep -q -- '--status success' "$STUB_LOG"; then ok "asks gh for this branch's green runs"; else bad "gh arguments: $(cat "$STUB_LOG")"; fi

case_ "(2) the green commit is two back, not the parent: still compared with it"
reset_runs; mark_green "$B"
changes; expect_code false "notes after B"

case_ "(3) a code change since the green commit: code jobs run"
commit "d" bin/tool
D=$C
reset_runs; mark_green "$HEAD_NOTES"
changes; expect_code true "bin/tool changed since the green commit"

case_ "(4) red in between: the red commit's code change is not forgotten"
# A green (checked); D red (never green); E notes. Compared with A, so D's change counts.
commit "e" docs/more.md
E=$C
reset_runs; mark_green "$A"
changes; expect_code true "code=true: D's change is between A and E"
# Once something after D is green, only what follows that is compared.
reset_runs; mark_green "$A"; mark_green "$D"
changes; expect_code false "green on D vouches for D; only notes after it"

case_ "(5) the nearest green ancestor wins, whichever run is newer"
reset_runs; mark_green "$A"; mark_green "$D"      # the older commit's run is listed first
changes; expect_code false "picks D (one commit back), not A"
reset_runs; mark_green "$D"; mark_green "$A"
changes; expect_code false "same answer in the other order"

case_ "(6) a green run only on a commit that is not an ancestor: everything runs"
g checkout -q -b side "$A"
commit "side" lib/side.sh
SIDE=$C
g checkout -q main
reset_runs; mark_green "$SIDE"
changes; expect_code true "non-ancestor does not count"
case "$LOG" in *"no green run"*) ok "says why" ;; *) bad "log: $LOG" ;; esac

case_ "(7) no green run at all: everything runs"
reset_runs
changes; expect_code true "empty run list"

case_ "(8) HEAD itself is already green: everything runs"
reset_runs; mark_green "$E"
changes; expect_code true "HEAD green"
case "$LOG" in *"HEAD already"*) ok "says why" ;; *) bad "log: $LOG" ;; esac

case_ "(9) a scheduled or by-hand run runs everything, whatever is green"
reset_runs; mark_green "$D"
for ev in schedule workflow_dispatch; do
  EVENT=$ev changes; expect_code true "$ev"
done

case_ "(10) gh failing or missing, or no branch: everything runs"
reset_runs; mark_green "$D"
STUB_GH_FAIL=1 changes; expect_code true "gh fails"
BRANCH="" changes; expect_code true "no branch name"
NOGH="$WORK/nogh"
mkdir -p "$NOGH"
ln -sf "$(command -v git)" "$NOGH/git"
: > "$OUTFILE"
LOG="$(cd "$REPO" && PATH="$NOGH" GITHUB_OUTPUT="$OUTFILE" "$BASH" "$CHANGES" 2>&1)"; OUT="$(cat "$OUTFILE")"
expect_code true "gh not installed"

case_ "(11) KEEP beats SKIP, and a file that matches neither is code"
commit "f" docs/note.md
F=$C
reset_runs; mark_green "$F"
commit "g" docs/note.md TASKS.md
changes; expect_code false "notes only"
reset_runs; mark_green "$F"
CI_KEEP='docs/note.md' changes; expect_code true "KEEP glob on a docs file"
commit "h" tests/fixtures/sample.md
H=$C
reset_runs; mark_green "$F"
changes; expect_code true "tests/fixtures/sample.md: default KEEP covers tests/*"
reset_runs; mark_green "$H"
commit "i" .github/workflows/ci.yml
changes; expect_code true ".github/ is not notes (matches no SKIP glob)"
commit "j" LICENSE
reset_runs; mark_green "$C"
commit "k" notes.txt
CI_SKIP='*.md *.txt' changes; expect_code false "CI_SKIP extended to *.txt"
changes; expect_code true "default SKIP does not cover *.txt"

case_ "(12) a file moved out of code into notes counts as code"
reset_runs
commit "l" bin/moved
L=$C
mark_green "$L"
g mv bin/moved docs/moved.md
g commit -q -m "move"
changes; expect_code true "rename bin/moved -> docs/moved.md"

case_ "(13) globs in CI_SKIP are not expanded against the working directory"
reset_runs; mark_green "$(g rev-parse HEAD)"
commit "m" docs/only.md
mkdir -p "$REPO/docs"; : > "$REPO/docs/x.md"   # a stray file a bare * could expand to
changes; expect_code false "docs/only.md is notes"
rm -f "$REPO/docs/x.md"

case_ "(17) a pull request's first run: the base branch's green run counts"
# HEAD_NOTES's history: A (code, green on main) then notes only. The feature branch has no run yet.
g checkout -q -b pr-first "$HEAD_NOTES"
reset_runs; printf '%s completed success main\n' "$A" > "$STUB_RUNS"
BRANCH=feature changes; expect_code true "without BASE_BRANCH: nothing of its own to compare with, so everything runs"
BRANCH=feature BASE_BRANCH=main changes; expect_code false "with BASE_BRANCH=main: compared with main's green A, only notes since"
if grep -q -- '--branch main' "$STUB_LOG"; then ok "asks gh for the base branch's green runs"; else bad "gh arguments: $(cat "$STUB_LOG")"; fi
reset_runs; printf '%s completed success other\n' "$A" > "$STUB_RUNS"
BRANCH=feature BASE_BRANCH=main changes; expect_code true "a green run on an unrelated branch does not count"
reset_runs; printf '%s completed success main\n' "$A" > "$STUB_RUNS"
: > "$STUB_LOG"; BRANCH=main BASE_BRANCH=main changes
if [ "$(grep -c -- '--branch main' "$STUB_LOG")" -eq 1 ]; then ok "BASE_BRANCH equal to BRANCH asks once"; else bad "asked: $(cat "$STUB_LOG")"; fi
g checkout -q -

case_ "(18) --help prints the header and exits 0"
if "$CHANGES" --help | grep -q 'Exit codes'; then ok "ci-changes.sh --help"; else bad "ci-changes.sh --help"; fi

case_ "(19) the project's .github/ci/config is the definition of content"
g checkout -q main
CFG_BASE="$(g rev-parse HEAD)"
reset_runs; mark_green "$CFG_BASE"
commit "n" data/export.csv notes.txt
changes; expect_code true "without a config: a .csv and a .txt are code"
mkdir -p "$REPO/.github/ci"
printf "CC_CI=1\nCI_SKIP='*.md docs/* data/* *.txt'\nCI_KEEP='src/*'\n" > "$REPO/.github/ci/config"
changes; expect_code false "the repo's config skips data/ and *.txt"
case "$LOG" in *"since ${CFG_BASE:0:9}"*) ok "still names the base" ;; *) bad "log: $LOG" ;; esac
CI_SKIP='*.md' changes; expect_code true "CI_SKIP in the environment wins over the config"
CI_SKIP='*.md docs/* data/* *.txt' CI_KEEP='data/*' changes; expect_code true "CI_KEEP in the environment wins over the config"
(cd "$REPO" && mkdir -p sub && cd sub && : > "$OUTFILE" && GITHUB_OUTPUT="$OUTFILE" "$CHANGES" > /dev/null 2>&1); OUT="$(cat "$OUTFILE")"
expect_code false "run from a folder below the repository's top: the same config"
printf "CI_SKIP='*.md'\nCI_KEEP=''\n" > "$WORK/cfg-narrow"
CI_CONFIG="$WORK/cfg-narrow" changes; expect_code true "CI_CONFIG names another file"
RC=0; LOG="$(cd "$REPO" && CI_CONFIG="$WORK/nope" GITHUB_OUTPUT="$OUTFILE" "$CHANGES" 2>&1)" || RC=$?
if [ "$RC" -eq 5 ]; then ok "a CI_CONFIG that is not there: exit 5"; else bad "missing CI_CONFIG: rc=$RC ($LOG)"; fi
rm -rf "$REPO/.github" "$REPO/sub"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
