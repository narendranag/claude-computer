#!/usr/bin/env bash
# ci-green.sh — the deploy gate: refuse unless CI vouches for the commit about to be deployed
# (docs/CI.md, "The deploy gate").
#
# Usage:
#   lib/ci/ci-green.sh [--clean]
#
# Call it first in a deploy recipe and let a non-zero exit stop the deploy. It looks at HEAD and takes
# three steps:
#
#   1. Only main, pushed, ships: after `git fetch origin main`, HEAD must be origin/main.
#   2. The base is the nearest ancestor of HEAD with a successful `ci` run on main that started from a
#      push or by hand (`workflow_dispatch`), never a pull request's run.
#   3. HEAD passes if it is the base, or if everything since the base is content (CI_SKIP and CI_KEEP
#      in .github/ci/config, read by lib/ci/ci-lib.sh; KEEP wins over SKIP). Otherwise it refuses and
#      prints the command that starts a fresh run.
#
# That is why a workflow can ignore content with a `paths` filter and still gate a deploy: a content-only
# commit never starts a run, and the gate does not need one. It also covers cancelled runs, a red run
# followed by content, a file renamed out of code, and a force-push.
#
#   --clean   also refuse while the working tree has uncommitted changes, for a deploy that ships the
#             tree rather than the commit
#
# Environment:
#   CI_WORKFLOW        workflow file to look up, default ci.yml
#   CI_CONFIG          the config file, when it is not .github/ci/config at the repo root
#   GITHUB_REPOSITORY  owner/name, passed to gh as --repo when set (otherwise gh reads the remote)
#   GH_TOKEN           a token gh can use, when gh is not logged in
#   CI_SKIP, CI_KEEP   beat the config when set, as in ci-changes.sh
#
# Exit codes: 0 vouched · 1 refused (not main, a dirty tree with --clean, no green ancestor, or code
# changed since it) · 2 bad argument · 3 cannot ask: gh missing, or gh failed · 5 CI_CONFIG names a file
# that is not there, or ci-lib.sh is not beside this script
#
# bash 3.2: no arrays, no mapfile.
set -euo pipefail

clean=0
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help) awk 'NR==1 {next} /^#/ {sub(/^# ?/, ""); print; next} {exit}' "$0"; exit 0 ;;
    --clean) clean=1 ;;
    -*) echo "ci-green: unknown option: $1" >&2; exit 2 ;;
    *) echo "ci-green: takes no arguments; it judges HEAD (see --help)" >&2; exit 2 ;;
  esac
  shift
done

src="${BASH_SOURCE[0]}"
case "$src" in */*) here="$(cd "${src%/*}" && pwd)" ;; *) here="$(pwd)" ;; esac
[ -f "$here/ci-lib.sh" ] || { echo "ci-green: ci-lib.sh is not beside this script ($here)" >&2; exit 5; }
# shellcheck source=ci-lib.sh
. "$here/ci-lib.sh"
ci_load_config

workflow="${CI_WORKFLOW:-ci.yml}"
refuse() { echo "ci-green: $*" >&2; exit "$EX_FAIL"; }
start="gh workflow run $workflow ${GITHUB_REPOSITORY:+--repo $GITHUB_REPOSITORY }--ref main"

command -v gh >/dev/null 2>&1 || { echo "ci-green: gh is not installed" >&2; exit "$EX_DEPS"; }

if [ "$clean" -eq 1 ] && [ -n "$(git status --porcelain)" ]; then
  refuse "uncommitted changes; commit and push first"
fi
git fetch -q origin main 2>/dev/null || refuse "cannot fetch origin/main"
head="$(git rev-parse HEAD)"
tip="$(git rev-parse origin/main)"
[ "$head" = "$tip" ] ||
  refuse "HEAD $(printf '%.9s' "$head") is not origin/main $(printf '%.9s' "$tip"): deploy main, pushed (git switch main; git pull)"

# Successful runs on main that started from a push or by hand. A pull request's run is of its merge
# commit, on another branch name, and never counts. A gh that fails is not "no green run": the gate
# cannot tell, and does not deploy on a guess.
if ! greens="$(gh run list ${GITHUB_REPOSITORY:+--repo "$GITHUB_REPOSITORY"} --workflow "$workflow" --branch main \
  --status success --limit 50 --json headSha,event \
  --jq '.[] | select(.event == "push" or .event == "workflow_dispatch") | .headSha' 2>/dev/null)"; then
  echo "ci-green: could not ask GitHub about ${head:0:9} (gh failed); not deploying on a guess" >&2
  exit "$EX_DEPS"
fi

base="" best=""
for sha in $greens; do
  git merge-base --is-ancestor "$sha" HEAD 2>/dev/null || continue
  d="$(git rev-list --count "$sha..HEAD")"
  if [ -z "$best" ] || [ "$d" -lt "$best" ]; then base="$sha" best="$d"; fi
done
[ -n "$base" ] || refuse "no successful ci run on main behind ${head:0:9}; wait for the run, or start one: $start"

if [ "$base" = "$head" ]; then
  echo "ci-green: CI passed on ${head:0:9}"
  exit 0
fi
# --no-renames: a file renamed out of code into notes shows as a delete and an add, not as the notes
# file alone.
while IFS= read -r f; do
  [ -n "$f" ] || continue
  if ci_is_code "$f"; then
    refuse "$f changed since the last green commit ${base:0:9}; wait for CI on ${head:0:9}, or start a run: $start"
  fi
done < <(git diff --name-only --no-renames "$base" HEAD)
echo "ci-green: CI passed on ${base:0:9}; only content since ($best commits)"
