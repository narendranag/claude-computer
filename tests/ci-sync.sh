#!/usr/bin/env bash
# tests/ci-sync.sh — bin/ci-sync (and lib/ci/compose.sh, which it shares with new-app) in throwaway git repos.
# Offline: prettier is a stub, nothing outside the temp folder is touched.
#
# Usage: ./tests/ci-sync.sh
#
# Cases: (1) --help · (2) a fresh cli repo gets every shared file, the config with CC_CI set, and tells how to turn
# the hook on · (3) a second run changes nothing · (4) an older layout (a `changes` job and a nightly run) is not
# overwritten: ci.yml.cc-ci-new, the old limits carried into the config, ci-changes.sh named, never deleted · (5) a
# custom workflow is not overwritten; one ci-sync wrote is replaced, until its marker is taken out · (6) an existing
# config is kept byte for byte except its CC_CI line · (7) dependabot.yml: written when absent, a different one gets
# .cc-ci-new · (8) --dry-run writes nothing, also on a dirty tree; a dirty tree is refused · (9) refusals that exit
# 2 and 5 · (10) the stack is detected, and --type overrides · (11) Markdown that fails Prettier is left out of the
# check, or reported · (12) --app-dir: files at the root, the app's scripts in its folder, a workflow that runs there,
# remembered in the config, a disagreeing flag refused · (13) --json · (14) a scaffold new-app made is already current
# · (15) lib/ci/compose.sh
#
# Exit codes: 0 every case passed · 1 a case failed · 3 a tool is missing
# bash 3.2: no arrays, no mapfile.
# SC2015: `ok` and `bad` never fail. SC2016: single quotes hold the text under test. SC1090, SC2031: a config is sourced in a
# subshell on purpose, to read its values without keeping them.
# shellcheck disable=SC1090,SC2015,SC2016,SC2031
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
for t in uv python3 git jq; do
  command -v "$t" > /dev/null 2>&1 || { echo "tests/ci-sync.sh: needs $t" >&2; exit 3; }
done
HAVE_RUBY=0; command -v ruby > /dev/null 2>&1 && HAVE_RUBY=1
TOOL="$ROOT/bin/ci-sync"
COMPOSE="$ROOT/lib/ci/compose.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-ci-sync-test.XXXXXX")" && pwd -P)"
. tests/home.sh
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT

export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
contains() { if grep -qF -- "$2" "$1"; then ok "$(basename "$1") says: $2"; else bad "$(basename "$1") has no '$2'"; fi; }
lacks() { if grep -qF -- "$2" "$1"; then bad "$(basename "$1") has '$2'"; else ok "$(basename "$1") lacks: $2"; fi; }
exists() { if [ -e "$1" ]; then ok "exists: ${1#"$WORK"/}"; else bad "missing: ${1#"$WORK"/}"; fi; }
absent() { if [ -e "$1" ]; then bad "should not exist: ${1#"$WORK"/}"; else ok "absent: ${1#"$WORK"/}"; fi; }
same() { if cmp -s "$1" "$2"; then ok "same: ${1#"$WORK"/}"; else bad "differs: ${1#"$WORK"/} from ${2#"$WORK"/}"; fi; }
# line FILE EXTENDED-REGEX: a line of the report
line() { if grep -qE -- "$2" "$1"; then ok "line: $2"; else bad "no line '$2' in $(basename "$1"): $(head -c 700 "$1" | tr '\n' '|')"; fi; }
clean() { is "$(git -C "$1" status --porcelain)" "" "the tree is clean ($2)"; }

CI="$(tr -d '[:space:]' < lib/ci/VERSION)"
is "$CI" "1" "lib/ci/VERSION is 1"

# ---------------------------------------------------------------- stand-ins
# prettier: a file with BADMD in it fails the way Prettier fails a file it would rewrite.
STUBS="$WORK/stubs"
mkdir -p "$STUBS"
cat > "$STUBS/prettier" << 'EOF'
#!/bin/sh
echo "prettier $*" >> "$STUB_LOG"
for f in "$@"; do
  case "$f" in --*) continue ;; esac
  if grep -q BADMD "$f"; then
    echo "[warn] $f" >&2
    echo "[warn] Code style issues found in the above file. Run Prettier with --write to fix." >&2
    exit 1
  fi
done
exit 0
EOF
chmod +x "$STUBS/prettier"
export STUB_LOG="$WORK/prettier.log"
: > "$STUB_LOG"
PATH="$STUBS:$ROOT/bin:$PATH"
# A PATH with no prettier and no npx, for the case where the Markdown check cannot run.
mkdir -p "$WORK/plain"
for t in uv python3 git bash sh env cat sed awk tr grep rm mkdir cp ln chmod mktemp dirname basename ls uname head tail sort wc cmp find xargs date; do
  p="$(command -v "$t" 2> /dev/null)" && ln -sf "$p" "$WORK/plain/$t"
done

mkdir -p "$WORK/packs-home"
OUT="$WORK/out.txt"
sync() { "$TOOL" "$@" > "$OUT" 2> "$WORK/err.txt"; }
commit() { git -C "$1" add -A && git -C "$1" commit -qm "${2:-init}"; }
# repo NAME: an empty git repo with the notes a scaffold has
repo() {
  d="$WORK/$1"; mkdir -p "$d"
  git -C "$d" init -q -b main
  printf '# %s\n' "$1" > "$d/README.md"
  printf '# Claude\n' > "$d/CLAUDE.md"
  printf '# Tasks\n' > "$d/TASKS.md"
  printf '# Decisions\n' > "$d/DECISIONS.md"
}
# cli_repo NAME: a Python project
cli_repo() {
  repo "$1"
  printf '[project]\nname = "%s"\nversion = "0.1.0"\n' "$1" > "$WORK/$1/pyproject.toml"
  printf 'setup:\n    uv sync\n' > "$WORK/$1/justfile"
  commit "$WORK/$1"
}
# web_repo NAME [DIR]: a Vite + Hono project, at the root or in DIR
web_repo() {
  repo "$1"
  mkdir -p "$WORK/$1/${2:-.}"
  printf '{"dependencies":{"hono":"4"},"devDependencies":{"vite":"7"}}\n' > "$WORK/$1/${2:-.}/package.json"
  printf 'setup:\n    pnpm install\n' > "$WORK/$1/${2:-.}/justfile"
  commit "$WORK/$1"
}
enable_packs() { printf 'enabled = ["app-cloudflare", "app-native"]\n' > "$CC_HOME/packs.toml"; }
disable_packs() { rm -f "$CC_HOME/packs.toml"; }

# ---------------------------------------------------------------- (1)
echo "(1) --help"
"$TOOL" --help > "$WORK/help.txt" 2>&1; rc=$?
is "$rc" "0" "--help exits 0"
contains "$WORK/help.txt" "ci-sync — "
contains "$WORK/help.txt" "Usage:"
contains "$WORK/help.txt" "Exit codes:"
contains "$WORK/help.txt" "--app-dir"
contains "$WORK/help.txt" "CI_APP_DIR"
contains "$WORK/help.txt" ".cc-ci-new"
contains "$WORK/help.txt" "never overwrites .github/ci/config"

# ---------------------------------------------------------------- (2)
echo "(2) a fresh cli repo"
cli_repo fresh
R="$WORK/fresh"
sync "$R"; rc=$?
is "$rc" "0" "exit 0 ($(head -c 300 "$WORK/err.txt" | tr '\n' ' '))"
line "$OUT" "^ci-sync: .*fresh \(cli, detected\) to CI version $CI"
for f in .github/ci/ci-lib.sh .github/ci/test-change.sh .githooks/pre-push .github/dependabot.yml .github/workflows/ci.yml .github/ci/config scripts/test_budget.py; do
  exists "$R/$f"
  line "$OUT" "^  created +$f\$"
done
same "$R/.github/ci/ci-lib.sh" lib/ci/ci-lib.sh
same "$R/.github/ci/test-change.sh" lib/ci/test-change.sh
same "$R/.githooks/pre-push" templates/_shared/githooks/pre-push
same "$R/scripts/test_budget.py" templates/cli/scripts/test_budget.py
absent "$R/.github/ci/ci-green.sh"
absent "$R/.github/ci/ci-changes.sh"
[ -x "$R/.github/ci/ci-lib.sh" ] && [ -x "$R/.github/ci/test-change.sh" ] && [ -x "$R/.githooks/pre-push" ] && ok "scripts and the hook are executable" || bad "scripts or the hook are not executable"
is "$(head -n 1 "$R/.github/workflows/ci.yml")" "# managed-by: claude-computer ci-sync (take this line out and ci-sync leaves the file alone)" "the workflow starts with the marker"
contains "$R/.github/workflows/ci.yml" "name: ci"
contains "$R/.github/workflows/ci.yml" '      - "!**/*.md"'
contains "$R/.github/workflows/ci.yml" '      - "src/**"'
lacks "$R/.github/workflows/ci.yml" "__CI_"
lacks "$R/.github/workflows/ci.yml" "working-directory: studio"
is "$(. "$R/.github/ci/config" && printf '%s|%s|%s|%s' "$CC_CI" "$CI_SKIP" "$CI_KEEP" "${CI_MD_SKIP-unset}")" "1|*.md docs/*|.github/* src/* tests/* scripts/*|" "config: CC_CI, CI_SKIP, CI_KEEP, and no Markdown left out"
contains "$R/.github/dependabot.yml" "package-ecosystem: uv"
if [ "$HAVE_RUBY" = 1 ]; then
  . tests/lib/scaffold-ci.sh
  is "$(ruby -e "$SCI_WORKFLOW_RB" "$R/.github/workflows/ci.yml" 2>&1)" "ok" "the workflow is one job with the shape docs/CI.md asks for"
  is "$(ruby -e "$SCI_PATHS_RB" "$R/.github/workflows/ci.yml" README.md=content docs/a.md=content notes/x.md=content src/a.py=code tests/t.py=code pyproject.toml=code .github/ci/config=code 2>&1)" "ok" "its paths filter agrees with the config"
else
  printf '    skip the workflow checks: no ruby\n'
fi
line "$OUT" "git config core.hooksPath .githooks"
line "$OUT" "^Undo: "
line "$OUT" "Nothing is committed"
git -C "$R" config core.hooksPath .githooks
sync "$R" --dry-run
lacks "$OUT" "git config core.hooksPath .githooks"

# ---------------------------------------------------------------- (3)
echo "(3) a second run changes nothing"
commit "$R" "ci"
sync "$R"; rc=$?
is "$rc" "0" "exit 0"
clean "$R" "second run"
line "$OUT" "^  unchanged +\.github/workflows/ci\.yml\$"
lacks "$OUT" "  created "
lacks "$OUT" "  updated "
line "$OUT" "^Undo: nothing was changed"

# ---------------------------------------------------------------- (4)
echo "(4) an older layout: a changes job and a nightly run"
cli_repo older
R="$WORK/older"
mkdir -p "$R/.github/workflows" "$R/.github/ci"
cat > "$R/.github/workflows/ci.yml" << 'EOF'
name: ci
on:
  push:
    branches: ["**"]
  schedule:
    - cron: "17 3 * * *"
jobs:
  changes:
    runs-on: ubuntu-latest
    steps:
      - env:
          CI_SKIP: "*.md docs/* data/*"
          CI_KEEP: "src/* tests/*"
        run: .github/ci/ci-changes.sh
  check:
    needs: changes
    runs-on: ubuntu-latest
    steps:
      - run: uv run pytest
EOF
printf '#!/usr/bin/env bash\necho old\n' > "$R/.github/ci/ci-changes.sh"
chmod +x "$R/.github/ci/ci-changes.sh"
commit "$R" "older layout"
cp "$R/.github/workflows/ci.yml" "$WORK/older-ci.before"
sync "$R"; rc=$?
is "$rc" "0" "exit 0 ($(head -c 300 "$WORK/err.txt" | tr '\n' ' '))"
same "$R/.github/workflows/ci.yml" "$WORK/older-ci.before"
exists "$R/.github/workflows/ci.yml.cc-ci-new"
line "$OUT" "^  created +\.github/workflows/ci\.yml\.cc-ci-new +workflow needs a hand merge"
line "$OUT" "jobs changes"
line "$OUT" "a schedule trigger"
is "$(. "$R/.github/ci/config" && printf '%s|%s' "$CI_SKIP" "$CI_KEEP")" "*.md docs/* data/*|src/* tests/*" "the old limits are carried into the new config"
line "$OUT" "carried from the old workflow"
exists "$R/.github/ci/ci-changes.sh"
line "$OUT" "\.github/ci/ci-changes\.sh is not used by CI version $CI"
contains "$R/.github/workflows/ci.yml.cc-ci-new" "# managed-by: claude-computer ci-sync"
same "$R/.githooks/pre-push" templates/_shared/githooks/pre-push

# ---------------------------------------------------------------- (4b)
echo "(4b) a workflow the 1.0.0 new-app wrote is recognised and replaced; an edited one is not"
LEG="lib/ci/legacy/v1.0.0"
# legacy_ci STACK SKIP KEEP: the workflow 1.0.0's new-app wrote, made the way it made it: the head with the two lists
# in, a blank line, the stack's jobs.
legacy_ci() {
  local h
  h="$(cat "$LEG/head.yml")"
  h="${h//__CI_SKIP__/$2}"
  h="${h//__CI_KEEP__/$3}"
  { printf '%s\n\n' "$h"; cat "$LEG/jobs-$1.yml"; }
}
if git rev-parse -q --verify v1.0.0 > /dev/null 2>&1; then
  for pair in head.yml:templates/_shared/ci/head.yml jobs-cli.yml:templates/_shared/ci/jobs-cli.yml \
    jobs-web.yml:packs/app-cloudflare/templates/ci/jobs-web.yml jobs-ssr.yml:packs/app-cloudflare/templates/ci/jobs-ssr.yml \
    jobs-site.yml:packs/app-cloudflare/templates/ci/jobs-site.yml jobs-mobile.yml:packs/app-native/templates/ci/jobs-mobile.yml \
    jobs-desktop.yml:packs/app-native/templates/ci/jobs-desktop.yml; do
    git show "v1.0.0:${pair#*:}" > "$WORK/leg.tmp"
    same "$LEG/${pair%%:*}" "$WORK/leg.tmp"
  done
else
  printf '    skip the comparison with v1.0.0: the tag is not here (a shallow clone)\n'
fi
contains "$LEG/head.yml" "CI runs only what a commit can affect. This job compares HEAD with the nearest ancestor"
contains "$LEG/head.yml" "run: .github/ci/ci-changes.sh"
legacy_repo() { # legacy_repo NAME STACK SKIP KEEP: a repo of that stack whose ci.yml is byte for byte a 1.0.0 scaffold's
  case "$2" in
    cli) cli_repo "$1" ;;
    *) web_repo "$1" ;;
  esac
  mkdir -p "$WORK/$1/.github/workflows" "$WORK/$1/.github/ci"
  legacy_ci "$2" "$3" "$4" > "$WORK/$1/.github/workflows/ci.yml"
  printf '#!/usr/bin/env bash\necho old\n' > "$WORK/$1/.github/ci/ci-changes.sh"
  chmod +x "$WORK/$1/.github/ci/ci-changes.sh"
  commit "$WORK/$1" "1.0.0 scaffold"
}
enable_packs
for st in cli web; do
  case "$st" in cli) lskip='*.md docs/*'; lkeep='src/* tests/*' ;; web) lskip='*.md docs/*'; lkeep='src/* public/* content/* e2e/* test/* tests/* drizzle/*' ;; esac
  legacy_repo "leg-$st" "$st" "$lskip" "$lkeep"
  R="$WORK/leg-$st"
  contains "$R/.github/workflows/ci.yml" "CI runs only what a commit can affect"
  sync "$R"; rc=$?
  is "$rc" "0" "$st: exit 0 ($(head -c 300 "$WORK/err.txt" | tr '\n' ' '))"
  "$COMPOSE" workflow "$st" --skip "$lskip" --keep "$lkeep" > "$WORK/leg-want.yml"
  same "$R/.github/workflows/ci.yml" "$WORK/leg-want.yml"
  absent "$R/.github/workflows/ci.yml.cc-ci-new"
  line "$OUT" "^  updated +\.github/workflows/ci\.yml +was a 1\.0\.0 scaffold's workflow"
  lacks "$OUT" "workflow needs a hand merge"
  is "$(. "$R/.github/ci/config" && printf '%s|%s' "$CI_SKIP" "$CI_KEEP")" "$lskip|$lkeep" "$st: the lists the old workflow carried are in the new config"
  exists "$R/.github/ci/ci-changes.sh"
  line "$OUT" "\.github/ci/ci-changes\.sh is not used by CI version $CI"
  is "$(head -n 1 "$R/.github/workflows/ci.yml")" "# managed-by: claude-computer ci-sync (take this line out and ci-sync leaves the file alone)" "$st: it is ci-sync's from now on"
  commit "$R" "synced"
  sync "$R"
  clean "$R" "$st: a second run"
done
# a changed list is carried too
legacy_repo leg-lists cli '*.md docs/* data/*' 'src/* tests/* tools/*'
sync "$WORK/leg-lists"
is "$(. "$WORK/leg-lists/.github/ci/config" && printf '%s|%s' "$CI_SKIP" "$CI_KEEP")" "*.md docs/* data/*|src/* tests/* tools/*" "an edited list is carried"
# the head is the scaffold's but a job was edited: not replaced, and it says the jobs differ
legacy_repo leg-edit cli '*.md docs/*' 'src/* tests/*'
printf '      - run: ./extra-step.sh\n' >> "$WORK/leg-edit/.github/workflows/ci.yml"
commit "$WORK/leg-edit" "an extra step"
cp "$WORK/leg-edit/.github/workflows/ci.yml" "$WORK/leg-edit.before"
sync "$WORK/leg-edit"; rc=$?
is "$rc" "0" "exit 0"
same "$WORK/leg-edit/.github/workflows/ci.yml" "$WORK/leg-edit.before"
exists "$WORK/leg-edit/.github/workflows/ci.yml.cc-ci-new"
line "$OUT" "workflow needs a hand merge: merge .github/workflows/ci.yml.cc-ci-new into .github/workflows/ci.yml by hand \(yours has: the jobs differ from the 1\.0\.0 scaffold's"
# the head edited: the same
legacy_repo leg-head cli '*.md docs/*' 'src/* tests/*'
sed 's/^name: ci$/name: ci # mine/' "$WORK/leg-head/.github/workflows/ci.yml" > "$WORK/leg-head.yml"
cp "$WORK/leg-head.yml" "$WORK/leg-head/.github/workflows/ci.yml"
commit "$WORK/leg-head" "an edited head"
sync "$WORK/leg-head"
same "$WORK/leg-head/.github/workflows/ci.yml" "$WORK/leg-head.yml"
exists "$WORK/leg-head/.github/workflows/ci.yml.cc-ci-new"
disable_packs

# ---------------------------------------------------------------- (5)
echo "(5) a custom workflow, and one ci-sync wrote"
cli_repo custom
R="$WORK/custom"
mkdir -p "$R/.github/workflows"
printf 'name: ci\non:\n  push:\n    branches: [main]\njobs:\n  check:\n    runs-on: ubuntu-latest\n    steps:\n      - run: uv run pytest\n  kit-lane:\n    runs-on: ubuntu-latest\n    steps:\n      - run: ./kit-only.sh\n' > "$R/.github/workflows/ci.yml"
commit "$R" "custom"
cp "$R/.github/workflows/ci.yml" "$WORK/custom-ci.before"
sync "$R"; rc=$?
is "$rc" "0" "exit 0"
same "$R/.github/workflows/ci.yml" "$WORK/custom-ci.before"
exists "$R/.github/workflows/ci.yml.cc-ci-new"
line "$OUT" "jobs kit-lane"
line "$OUT" "workflow needs a hand merge: merge .github/workflows/ci.yml.cc-ci-new into .github/workflows/ci.yml by hand"
# a workflow ci-sync wrote is replaced, edits and all
cli_repo mine
R="$WORK/mine"
sync "$R"; commit "$R" "synced"
printf '# a hand edit\n' >> "$R/.github/workflows/ci.yml"
commit "$R" "edited"
sync "$R"; rc=$?
is "$rc" "0" "exit 0"
lacks "$R/.github/workflows/ci.yml" "a hand edit"
absent "$R/.github/workflows/ci.yml.cc-ci-new"
line "$OUT" "^  updated +\.github/workflows/ci\.yml\$"
# without its marker it is the owner's
commit "$R" "restored"
sed '1d' "$R/.github/workflows/ci.yml" > "$WORK/mine-nomarker.yml"
cp "$WORK/mine-nomarker.yml" "$R/.github/workflows/ci.yml"
commit "$R" "no marker"
sync "$R"; rc=$?
is "$rc" "0" "exit 0"
same "$R/.github/workflows/ci.yml" "$WORK/mine-nomarker.yml"
exists "$R/.github/workflows/ci.yml.cc-ci-new"
line "$OUT" "workflow needs a hand merge"

# ---------------------------------------------------------------- (6)
echo "(6) an existing config is kept byte for byte except CC_CI"
cli_repo cfg
R="$WORK/cfg"
mkdir -p "$R/.github/ci"
printf '# mine\nCC_CI=0\nCI_SKIP='"'"'*.md notes/*'"'"'\nCI_KEEP='"'"'src/*'"'"'\nCORE_PATHS='"'"'src/core/*'"'"'\n\n# my own line\nCOLOR=red   # kept\n' > "$R/.github/ci/config"
commit "$R" "config"
sync "$R"; rc=$?
is "$rc" "0" "exit 0"
printf '# mine\nCC_CI=%s\nCI_SKIP='"'"'*.md notes/*'"'"'\nCI_KEEP='"'"'src/*'"'"'\nCORE_PATHS='"'"'src/core/*'"'"'\n\n# my own line\nCOLOR=red   # kept\n' "$CI" > "$WORK/cfg-want"
same "$R/.github/ci/config" "$WORK/cfg-want"
line "$OUT" "^  updated +\.github/ci/config +CC_CI updated to $CI"
line "$OUT" "review CI_SKIP and CI_KEEP"
# the workflow's paths filter follows the project's own lists
contains "$R/.github/workflows/ci.yml" '      - "!notes/**"'
contains "$R/.github/workflows/ci.yml" '      - "src/**"'
lacks "$R/.github/workflows/ci.yml" '      - "tests/**"'
# no CC_CI line yet: one is added at the end, the rest is untouched
cli_repo cfg2
R="$WORK/cfg2"
mkdir -p "$R/.github/ci"
printf "CI_SKIP='*.md'\nCI_KEEP='src/*'\n" > "$R/.github/ci/config"
commit "$R" "config"
sync "$R"
is "$(cat "$R/.github/ci/config")" "CI_SKIP='*.md'
CI_KEEP='src/*'

# The version of the shared CI files this project carries (ci-sync writes it).
CC_CI=$CI" "a config with no CC_CI line gets one at the end"
# a quoted CC_CI is read and replaced
cli_repo cfg3
R="$WORK/cfg3"
mkdir -p "$R/.github/ci"
printf 'CC_CI="0"\nCI_SKIP='"'"'*.md'"'"'\n' > "$R/.github/ci/config"
commit "$R" "config"
sync "$R"
is "$(cat "$R/.github/ci/config")" "CC_CI=$CI
CI_SKIP='*.md'" "CC_CI=\"0\" becomes CC_CI=$CI, nothing else moves"

# ---------------------------------------------------------------- (7)
echo "(7) dependabot.yml"
cli_repo dep
R="$WORK/dep"
mkdir -p "$R/.github"
printf 'version: 2\nupdates: []\n' > "$R/.github/dependabot.yml"
commit "$R" "my dependabot"
sync "$R"
is "$(cat "$R/.github/dependabot.yml")" "version: 2
updates: []" "an existing dependabot.yml that differs is not touched"
exists "$R/.github/dependabot.yml.cc-ci-new"
contains "$R/.github/dependabot.yml.cc-ci-new" "package-ecosystem: uv"
line "$OUT" "^  created +\.github/dependabot\.yml\.cc-ci-new +differs from yours: merge by hand"
cp "$WORK/fresh/.github/dependabot.yml" "$R/.github/dependabot.yml"
rm "$R/.github/dependabot.yml.cc-ci-new"
commit "$R" "same dependabot"
sync "$R"
absent "$R/.github/dependabot.yml.cc-ci-new"
line "$OUT" "^  unchanged +\.github/dependabot\.yml\$"

# ---------------------------------------------------------------- (8)
echo "(8) --dry-run, and a dirty tree"
cli_repo dry
R="$WORK/dry"
sync "$R" --dry-run; rc=$?
is "$rc" "0" "exit 0"
line "$OUT" "^  would be created +\.github/ci/ci-lib\.sh\$"
line "$OUT" "^dry run: nothing written"
clean "$R" "dry run"
printf 'x\n' > "$R/untracked.txt"
sync "$R" --dry-run; rc=$?
is "$rc" "0" "a dirty tree and --dry-run: exit 0"
sync "$R"; rc=$?
is "$rc" "1" "a dirty tree: exit 1"
contains "$WORK/err.txt" "uncommitted changes"
absent "$R/.github"
rm "$R/untracked.txt"

# ---------------------------------------------------------------- (9)
echo "(9) refusals"
sync; rc=$?
is "$rc" "2" "no repo: exit 2"
sync --no-such-flag; rc=$?
is "$rc" "2" "an unknown flag: exit 2"
sync "$WORK/nowhere"; rc=$?
is "$rc" "2" "no such folder: exit 2"
mkdir -p "$WORK/plain-folder"
sync "$WORK/plain-folder"; rc=$?
is "$rc" "2" "not a git repo: exit 2"
contains "$WORK/err.txt" "not the top of a git repo"
repo unknown; commit "$WORK/unknown"
sync "$WORK/unknown"; rc=$?
is "$rc" "2" "a stack that cannot be told: exit 2"
contains "$WORK/err.txt" "pass --type"
sync "$WORK/unknown" --type nonsense; rc=$?
is "$rc" "2" "a bad --type: exit 2"
sync "$WORK/unknown" --type cli --dry-run; rc=$?
is "$rc" "0" "--type gives the stack: exit 0"
disable_packs
sync "$WORK/unknown" --type web --dry-run; rc=$?
is "$rc" "5" "web with the app-cloudflare pack off: exit 5"
contains "$WORK/err.txt" "claude-computer pack add app-cloudflare"
sync "$WORK/unknown" --type desktop --dry-run; rc=$?
is "$rc" "5" "desktop with the app-native pack off: exit 5"
contains "$WORK/err.txt" "claude-computer pack add app-native"
absent "$WORK/unknown/.github"

# ---------------------------------------------------------------- (10)
echo "(10) the stack is detected"
enable_packs
det() { # det NAME TYPE: the repo is detected as TYPE
  sync "$WORK/$1" --dry-run --json; rc=$?
  is "$rc" "0" "$1: exit 0"
  is "$(jq -r '[.type, .type_source] | join(",")' "$OUT")" "$2,detected" "$1 is $2"
}
repo d-site; printf '{"dependencies":{"astro":"5"}}\n' > "$WORK/d-site/package.json"; commit "$WORK/d-site"; det d-site site
repo d-ssr; printf '{"dependencies":{"@tanstack/react-start":"1"}}\n' > "$WORK/d-ssr/package.json"; commit "$WORK/d-ssr"; det d-ssr ssr
repo d-web; printf '{"dependencies":{"hono":"4"},"devDependencies":{"@cloudflare/vite-plugin":"1","vite":"7"}}\n' > "$WORK/d-web/package.json"; commit "$WORK/d-web"; det d-web web
repo d-mobile; printf '{"dependencies":{"expo":"54"}}\n' > "$WORK/d-mobile/package.json"; commit "$WORK/d-mobile"; det d-mobile mobile
repo d-desktop; mkdir -p "$WORK/d-desktop/src-tauri"; printf '{}\n' > "$WORK/d-desktop/src-tauri/tauri.conf.json"; printf '{}\n' > "$WORK/d-desktop/package.json"; commit "$WORK/d-desktop"; det d-desktop desktop
repo d-cli; printf '[project]\nname = "x"\n' > "$WORK/d-cli/pyproject.toml"; commit "$WORK/d-cli"; det d-cli cli
sync "$WORK/d-web" --type site --dry-run --json
is "$(jq -r '[.type, .type_source] | join(",")' "$OUT")" "site,flag" "--type beats detection"
# web, ssr and site have a deploy: the gate is copied; mobile, desktop and cli have none
R="$WORK/d-web"; sync "$R"
exists "$R/.github/ci/ci-green.sh"
same "$R/.github/ci/ci-green.sh" lib/ci/ci-green.sh
contains "$R/.github/dependabot.yml" "package-ecosystem: npm"
contains "$R/.github/dependabot.yml" '      - dependency-name: "@playwright/test"'
absent "$R/scripts/test_budget.py"
R="$WORK/d-desktop"; sync "$R"
absent "$R/.github/ci/ci-green.sh"
contains "$R/.github/dependabot.yml" "package-ecosystem: cargo"
contains "$R/.github/dependabot.yml" "directory: /src-tauri"
is "$(. "$R/.github/ci/config" && printf '%s' "$CI_KEEP")" ".github/* src/* src-tauri/* public/* tests/*" "desktop's CI_KEEP"
disable_packs

# ---------------------------------------------------------------- (11)
echo "(11) Markdown that fails Prettier is left out of the check"
cli_repo md1
R="$WORK/md1"
printf '# Bad\n\nBADMD\n' > "$R/README.md"
commit "$R" "an old note"
sync "$R"; rc=$?
is "$rc" "0" "exit 0"
is "$(. "$R/.github/ci/config" && printf '%s' "$CI_MD_SKIP")" "README.md" "README.md is left out in the new config"
line "$OUT" "README\.md fails Prettier: left out of the Markdown check \(CI_MD_SKIP in \.github/ci/config\)"
lacks "$OUT" "will refuse the first push"
contains "$R/.github/workflows/ci.yml" 'ci_matches "$f" "$CI_MD_SKIP"'
# an existing config without the line gets it, at the end; nothing else changes
cli_repo md2
R="$WORK/md2"
mkdir -p "$R/.github/ci"
printf "CC_CI=0\nCI_SKIP='*.md'\n" > "$R/.github/ci/config"
printf '# Bad\n\nBADMD\n' > "$R/TASKS.md"
commit "$R" "config and an old note"
sync "$R"
is "$(head -n 2 "$R/.github/ci/config")" "CC_CI=$CI
CI_SKIP='*.md'" "the config's own lines are untouched"
is "$(. "$R/.github/ci/config" && printf '%s' "$CI_MD_SKIP")" "TASKS.md" "CI_MD_SKIP is added"
# a config that has the line is the owner's: the failure is reported
cli_repo md3
R="$WORK/md3"
mkdir -p "$R/.github/ci"
printf "CC_CI=0\nCI_MD_SKIP='README.md'\n" > "$R/.github/ci/config"
printf '# Bad\n\nBADMD\n' > "$R/DECISIONS.md"
commit "$R" "config and an old note"
sync "$R"
is "$(cat "$R/.github/ci/config")" "CC_CI=$CI
CI_MD_SKIP='README.md'" "a CI_MD_SKIP that is there is not edited"
line "$OUT" "DECISIONS\.md fails Prettier and is not in CI_MD_SKIP: the first push will be refused"
# a file that passes is not listed; a repo with no notes needs no check
cli_repo md4
sync "$WORK/md4" --json
is "$(jq -c '.markdown' "$OUT")" '{"checked":true,"failing":[],"left_out":[]}' "--json: nothing fails"
# no prettier here: said, and nothing is left out
cli_repo md5
R="$WORK/md5"
printf '# Bad\n\nBADMD\n' > "$R/README.md"
commit "$R" "an old note"
PATH="$WORK/plain" "$TOOL" "$R" --json > "$OUT" 2> "$WORK/err.txt"; rc=$?
is "$rc" "0" "without prettier: exit 0 ($(head -c 300 "$WORK/err.txt" | tr '\n' ' '))"
is "$(jq -c '.markdown.checked' "$OUT")" "false" "--json: the Markdown was not checked"
is "$(. "$R/.github/ci/config" && printf '%s' "$CI_MD_SKIP")" "" "nothing is left out on a guess"
PATH="$WORK/plain" "$TOOL" "$WORK/md5" --dry-run > "$OUT" 2> "$WORK/err.txt"
line "$OUT" "Markdown was not checked: prettier is not installed here"

# ---------------------------------------------------------------- (12)
echo "(12) --app-dir: an app in a subfolder"
enable_packs
web_repo sub studio
R="$WORK/sub"
sync "$R"; rc=$?
is "$rc" "2" "no flag, no config, the app not at the root: stack not detected, exit 2"
sync "$R" --app-dir studio --dry-run; rc=$?
is "$rc" "0" "--dry-run exit 0"
line "$OUT" "\(web, detected\) to CI version $CI"
absent "$R/.github"
sync "$R" --app-dir studio/; rc=$?
is "$rc" "0" "a real run (a trailing slash is fine): exit 0 ($(head -c 300 "$WORK/err.txt" | tr '\n' ' '))"
for f in .github/ci/ci-lib.sh .github/ci/test-change.sh .github/ci/ci-green.sh .githooks/pre-push .github/dependabot.yml .github/workflows/ci.yml .github/ci/config; do
  exists "$R/$f"
done
absent "$R/studio/.github"
absent "$R/studio/.githooks"
same "$R/.github/ci/ci-green.sh" lib/ci/ci-green.sh
cfg="$R/.github/ci/config"
is "$(. "$cfg" && printf '%s|%s|%s|%s' "$CC_CI" "$CI_APP_DIR" "$CI_SKIP" "$CI_KEEP")" "$CI|studio|*|studio/* scripts/* .github/*" "config: CC_CI, CI_APP_DIR, CI_SKIP and CI_KEEP for an app in studio/"
contains "$R/.github/dependabot.yml" "directory: /studio"
wf="$R/.github/workflows/ci.yml"
contains "$wf" "    defaults:"
contains "$wf" "        working-directory: studio"
contains "$wf" '      - "studio/**"'
contains "$wf" '      - "scripts/**"'
contains "$wf" '      - ".github/**"'
lacks "$wf" '      - "!**/*.md"'
# the test-change check and the Markdown check run at the root, and they are the only steps that do
is "$(grep -c 'working-directory: \.$' "$wf")" "2" "two steps run at the root"
if awk '/name: Test-change check/{f=1} f&&/working-directory: \./{ok=1} f&&/run:/{exit} END{exit !ok}' "$wf"; then ok "the test-change step runs at the root"; else bad "the test-change step has no working-directory: ."; fi
if awk '/name: Markdown is Prettier-formatted/{f=1} f&&/working-directory: \./{ok=1} f&&/run:/{exit} END{exit !ok}' "$wf"; then ok "the Markdown step runs at the root"; else bad "the Markdown step has no working-directory: ."; fi
if [ "$HAVE_RUBY" = 1 ]; then
  is "$(ruby -e "$SCI_WORKFLOW_RB" "$wf" 15 2>&1)" "ok" "the adapted workflow is still one job in the shape docs/CI.md asks for (web: 15 minutes)"
  is "$(ruby -e "$SCI_PATHS_RB" "$wf" README.md=content notes/x.md=content studio/src/a.ts=code studio/README.md=code scripts/a.sh=code .github/x.yml=code 2>&1)" "ok" "its paths filter agrees with the config"
  is "$(ruby -e 'require "yaml"; d = YAML.load_file(ARGV[0]); puts d["jobs"]["check"]["defaults"]["run"]["working-directory"]' "$wf" 2>&1)" "studio" "defaults.run.working-directory is on the job"
fi
line "$OUT" "the app's justfile calls ../\.github/ci/ci-green\.sh"
# remembered: no flag the second time, and nothing changes
commit "$R" "synced"
sync "$R"; rc=$?
is "$rc" "0" "a re-run without the flag: exit 0"
line "$OUT" "\(web, detected\) to CI version $CI"
clean "$R" "re-run without the flag"
sync "$R" --app-dir studio --json; rc=$?
is "$rc" "0" "the same flag again: exit 0"
is "$(jq -r '.app_dir' "$OUT")" "studio" "--json carries app_dir"
sync "$R" --app-dir other; rc=$?
is "$rc" "2" "a flag that disagrees with the config: exit 2"
contains "$WORK/err.txt" "CI_APP_DIR=studio"
contains "$WORK/err.txt" "--app-dir other"
for bad_dir in nowhere /abs ../up . studio/package.json; do
  web_repo "badsub" studio 2> /dev/null
  sync "$WORK/badsub" --app-dir "$bad_dir" --dry-run; rc=$?
  is "$rc" "2" "--app-dir $bad_dir: exit 2"
  rm -rf "$WORK/badsub"
done
# an existing config that has no CI_APP_DIR gets it, nothing else changes
web_repo subcfg studio
R="$WORK/subcfg"
mkdir -p "$R/.github/ci"
printf "CC_CI=0\nCI_SKIP='*.md notes/*'\nCI_KEEP='studio/src/*'\n" > "$R/.github/ci/config"
commit "$R" "config"
sync "$R" --app-dir studio; rc=$?
is "$rc" "0" "exit 0"
is "$(head -n 3 "$R/.github/ci/config")" "CC_CI=$CI
CI_SKIP='*.md notes/*'
CI_KEEP='studio/src/*'" "the config's own lines are untouched"
is "$(. "$R/.github/ci/config" && printf '%s' "$CI_APP_DIR")" "studio" "CI_APP_DIR is added"
line "$OUT" "added CI_APP_DIR='studio'"
# a config that names the root and a flag that names a folder disagree
web_repo subroot studio
R="$WORK/subroot"
mkdir -p "$R/.github/ci"; printf "CC_CI=0\nCI_APP_DIR=''\n" > "$R/.github/ci/config"; commit "$R" "config"
sync "$R" --app-dir studio; rc=$?
is "$rc" "2" "an empty CI_APP_DIR and --app-dir studio: exit 2"
# a cli app in a subfolder: its own scripts go in its folder, and a copy at the root is named, never deleted
repo subcli
mkdir -p "$WORK/subcli/api" "$WORK/subcli/scripts"
printf '[project]\nname = "api"\n' > "$WORK/subcli/api/pyproject.toml"
printf '# an old copy\n' > "$WORK/subcli/scripts/test_budget.py"
commit "$WORK/subcli"
sync "$WORK/subcli" --app-dir api; rc=$?
is "$rc" "0" "exit 0"
same "$WORK/subcli/api/scripts/test_budget.py" templates/cli/scripts/test_budget.py
exists "$WORK/subcli/scripts/test_budget.py"
line "$OUT" "scripts/test_budget\.py is now api/scripts/test_budget\.py: delete the old copy"
contains "$WORK/subcli/.github/dependabot.yml" "package-ecosystem: uv"
contains "$WORK/subcli/.github/dependabot.yml" "directory: /api"
contains "$WORK/subcli/.github/workflows/ci.yml" '. "$GITHUB_WORKSPACE/.github/ci/ci-lib.sh"'
disable_packs

# ---------------------------------------------------------------- (13)
echo "(13) --json"
cli_repo js
sync "$WORK/js" --json; rc=$?
is "$rc" "0" "exit 0"
is "$(jq -c '[.ok, .type, .type_source, .ci_version, .app_dir, .dry_run]' "$OUT")" '[true,"cli","detected",1,"",false]' "the header fields"
is "$(jq -r '[.files[] | select(.path == ".github/ci/ci-lib.sh")] | .[0].action' "$OUT")" "created" "a file's action"
is "$(jq -c '[.workflow.status, .config.action]' "$OUT")" '["written","created"]' "workflow and config"
is "$(jq -c '.workflow.custom' "$OUT")" '[]' "no custom workflow parts"
is "$(jq -r '.undo' "$OUT" | sed "s#$WORK/js#REPO#" | cut -c1-60)" "git -C REPO clean -f -- .github/ci/ci-lib.sh .github/ci/test" "the undo command removes the new files, and only those"
sync "$WORK/older" --json --dry-run
is "$(jq -c '[.workflow.status, .workflow.custom]' "$OUT")" '["hand-merge",["jobs changes","a schedule trigger"]]' "a hand merge names what is custom"
is "$(jq -c '[.stale[]]' "$OUT")" '[".github/ci/ci-changes.sh"]' "stale copies are named"
printf 'x\n' > "$WORK/js/README.md"
sync "$WORK/js" --json; rc=$?
is "$rc" "1" "a dirty tree with --json: exit 1"
is "$(wc -c < "$OUT" | tr -d ' ')" "0" "and no result is printed (the error is on stderr)"

# ---------------------------------------------------------------- (14)
echo "(14) a scaffold new-app made is already current"
SC="$WORK/scaffold"
mkdir -p "$SC/stubs" "$SC/dir"
cat > "$SC/stubs/uv" << 'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  init)
    name="" dir=""
    shift
    while [ $# -gt 0 ]; do
      case "$1" in --name) name="$2"; shift ;; --package) ;; *) dir="$1" ;; esac
      shift
    done
    pkg="$(printf '%s' "$name" | tr - _)"
    mkdir -p "$dir/src/$pkg"
    printf '[project]\nname = "%s"\nversion = "0.1.0"\n' "$name" > "$dir/pyproject.toml"
    printf 'def main() -> None:\n    print("stub")\n' > "$dir/src/$pkg/__init__.py"
    exit 0 ;;
  add) exit 0 ;;
esac
exec "$REAL_UV" "$@"
EOF
printf '#!/usr/bin/env bash\nexit 0\n' > "$SC/stubs/gh"
chmod +x "$SC/stubs"/*
REAL_UV="$(command -v uv)"
export REAL_UV
PATH="$SC/stubs:$PATH" "$ROOT/bin/new-app" cli demo --dir "$SC/dir" --no-remote > "$WORK/newapp.out" 2> "$WORK/newapp.err"; rc=$?
is "$rc" "0" "new-app cli exits 0 ($(head -c 300 "$WORK/newapp.err" | tr '\n' ' '))"
sync "$SC/dir/demo"; rc=$?
is "$rc" "0" "ci-sync exits 0"
clean "$SC/dir/demo" "ci-sync on a new-app scaffold"
lacks "$OUT" "  updated "
lacks "$OUT" "  created "
line "$OUT" "^Undo: nothing was changed"

# ---------------------------------------------------------------- (15)
echo "(15) lib/ci/compose.sh"
"$COMPOSE" --help > "$WORK/c-help.txt" 2>&1; rc=$?
is "$rc" "0" "--help exits 0"
contains "$WORK/c-help.txt" "Usage:"
"$COMPOSE" > "$OUT" 2>&1; rc=$?
is "$rc" "2" "no command: exit 2"
"$COMPOSE" workflow ruby --skip '*.md' --keep 'src/*' > "$OUT" 2>&1; rc=$?
is "$rc" "2" "an unknown stack: exit 2"
"$COMPOSE" workflow cli --keep 'src/*' > "$OUT" 2>&1; rc=$?
is "$rc" "2" "workflow without --skip: exit 2"
"$COMPOSE" defaults cli > "$OUT" 2>&1; rc=$?
is "$rc" "0" "defaults: exit 0"
is "$(cat "$OUT")" "CI_SKIP=*.md docs/*
CI_KEEP=.github/* src/* tests/* scripts/*
CI_INTEGRATION_GLOB=tests/integration/*" "defaults for cli"
"$COMPOSE" defaults web > "$OUT" 2>&1
is "$(sed -n 2p "$OUT")" "CI_KEEP=.github/* src/* public/* content/* e2e/* test/* tests/* drizzle/*" "defaults for web"
"$COMPOSE" workflow cli --skip '*.md docs/*' --keep 'src/*' > "$OUT" 2>&1
is "$(sed -n '/^    paths:/,/^  pull_request:/p' "$OUT" | head -n 4 | tr '\n' '|')" '    paths:|      - "**"|      - "!**/*.md"|      - "!docs/**"|' "the paths filter: a glob with no slash matches at any depth, /* means everything below"
"$COMPOSE" config cli --version 7 --skip '*.md' --keep 'src/*' --md-skip 'README.md' > "$OUT" 2>&1
is "$(. "$OUT" && printf '%s|%s|%s|%s' "$CC_CI" "$CI_SKIP" "$CI_KEEP" "$CI_MD_SKIP")" "7|*.md|src/*|README.md" "config: the values go in"
lacks "$OUT" "__CI_"
"$COMPOSE" dependabot desktop --app-dir ui > "$OUT" 2>&1
is "$(grep -c 'directory:' "$OUT")" "3" "dependabot for desktop: Actions, npm, cargo"
contains "$OUT" "directory: /ui/src-tauri"

# ---------------------------------------------------------------- (16)
echo "(16) web, ssr and site: the 15-minute check job and the app's two scripts"
enable_packs
is "$("$COMPOSE" scripts web | tr '\n' ' ')" "packs/app-cloudflare/templates/scripts/test-budget.mjs packs/app-cloudflare/templates/scripts/e2e-deploy.sh packs/app-cloudflare/templates/scripts/mutate-review.sh packs/app-cloudflare/templates/scripts/flaky-report.sh " "compose scripts: the pack's four for web"
is "$("$COMPOSE" scripts site | wc -l | tr -d ' ')" "4" "compose scripts: and for site"
is "$("$COMPOSE" scripts cli)" "" "compose scripts: none for cli"
is "$("$COMPOSE" scripts mobile)" "" "compose scripts: none for mobile"
for st in web ssr site; do
  "$COMPOSE" workflow "$st" --skip '*.md' --keep 'src/*' > "$OUT" 2>&1
  is "$(grep -c 'timeout-minutes: 15$' "$OUT")" "1" "compose workflow $st: the check job has 15 minutes"
done
for st in cli mobile desktop; do
  "$COMPOSE" workflow "$st" --skip '*.md' --keep 'src/*' > "$OUT" 2>&1
  is "$(grep -c 'timeout-minutes: 10$' "$OUT")" "1" "compose workflow $st: the check job has 10 minutes"
done
lacks "$OUT" "__CI_TIMEOUT__"
web_repo webtime
R="$WORK/webtime"
sync "$R"; rc=$?
is "$rc" "0" "ci-sync on a web repo: exit 0 ($(head -c 300 "$WORK/err.txt" | tr '\n' ' '))"
contains "$R/.github/workflows/ci.yml" "timeout-minutes: 15"
for f in test-budget.mjs e2e-deploy.sh; do
  exists "$R/scripts/$f"
  same "$R/scripts/$f" "packs/app-cloudflare/templates/scripts/$f"
  if [ -x "$R/scripts/$f" ]; then ok "scripts/$f is executable"; else bad "scripts/$f is not executable"; fi
  line "$OUT" "scripts/$f"
done
commit "$R" "ci"
sync "$R"
clean "$R" "a second ci-sync on the web repo"
# a changed copy is brought back, and the report says it updated it
printf '// edited\n' >> "$R/scripts/test-budget.mjs"
commit "$R" "edited"
sync "$R"
same "$R/scripts/test-budget.mjs" "packs/app-cloudflare/templates/scripts/test-budget.mjs"
line "$OUT" "updated +scripts/test-budget.mjs"
# a cli repo gets neither script and the 10-minute job
cli_repo clitime
sync "$WORK/clitime"
absent "$WORK/clitime/scripts/e2e-deploy.sh"
absent "$WORK/clitime/scripts/test-budget.mjs"
contains "$WORK/clitime/.github/workflows/ci.yml" "timeout-minutes: 10"
# an app in a subfolder keeps its scripts in its folder, and the repo's scripts/ gets none
web_repo websub apps
sync "$WORK/websub" --app-dir apps; rc=$?
is "$rc" "0" "ci-sync --app-dir on a web repo: exit 0"
exists "$WORK/websub/apps/scripts/test-budget.mjs"
exists "$WORK/websub/apps/scripts/e2e-deploy.sh"
absent "$WORK/websub/scripts/e2e-deploy.sh"
contains "$WORK/websub/.github/workflows/ci.yml" "timeout-minutes: 15"
# the script finds the repo's ci-lib.sh and config from the app's folder (git init'd, committed, a Playwright config)
printf 'export default {};\n' > "$WORK/websub/apps/playwright.config.ts"
printf '#!/bin/sh\n[ "$1" = exec ] && [ "$2" = playwright ] || exit 0\nshift 2\ncase "$1" in --version) echo "Version 1.0.0" ;; esac\nexit 0\n' > "$WORK/stubs/pnpm"
chmod +x "$WORK/stubs/pnpm"
commit "$WORK/websub" "app"
( cd "$WORK/websub/apps" && env -u CLAUDECODE TMPDIR="$WORK" scripts/e2e-deploy.sh > "$OUT" 2>&1 ); rc=$?
is "$rc" "0" "e2e-deploy.sh run from <app>/ finds the repo's ci-lib.sh and config ($(head -c 300 "$OUT" | tr '\n' ' '))"
rm -f "$WORK/stubs/pnpm"
# a scaffold new-app made is already current
rm -rf "$WORK/newweb"; mkdir -p "$WORK/newweb"
"$ROOT/bin/new-app" web demo --dir "$WORK/newweb" --no-remote > "$WORK/newapp.out" 2> "$WORK/newapp.err"; rc=$?
is "$rc" "0" "new-app web exits 0 ($(head -c 300 "$WORK/newapp.err" | tr '\n' ' '))"
sync "$WORK/newweb/demo"; rc=$?
is "$rc" "0" "ci-sync on a new-app web scaffold exits 0"
clean "$WORK/newweb/demo" "ci-sync on a new-app web scaffold"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
