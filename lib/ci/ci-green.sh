#!/usr/bin/env bash
# ci-green.sh — exit 0 only if the `ci` workflow is green on this exact commit.
#
# Usage:
#   lib/ci/ci-green.sh [--clean] [<commit>]       (default: HEAD)
#
# A deploy gate: what goes to production is what CI checked. Call it first in a deploy recipe and
# let a non-zero exit stop the deploy. It looks at the newest `ci` run for the commit, so a
# red or still-running re-run counts against it; a commit nobody has pushed has no run and is
# refused. A run whose code jobs were skipped by lib/ci/ci-changes.sh is still green, and it is
# sound: ci-changes only skips what the nearest earlier green run already vouched for.
#
#   --clean   also refuse while the working tree has uncommitted changes, for a deploy that ships
#             the tree rather than a named commit
#
# Environment:
#   CI_WORKFLOW        workflow file to look up, default ci.yml
#   GITHUB_REPOSITORY  owner/name, passed to gh as --repo when set (otherwise gh reads the remote)
#   GH_TOKEN           a token gh can use, when gh is not logged in
#
# Exit codes: 0 green · 1 not green (red, still running, no run for the commit, or a dirty tree
# with --clean) · 2 bad argument or unknown commit · 3 cannot ask: gh missing, or gh failed
#
# bash 3.2: no arrays, no mapfile.
set -euo pipefail

clean=0
rev=""
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help) awk 'NR==1 {next} /^#/ {sub(/^# ?/, ""); print; next} {exit}' "$0"; exit 0 ;;
    --clean) clean=1 ;;
    -*) echo "ci-green: unknown option: $1" >&2; exit 2 ;;
    *) [ -z "$rev" ] || { echo "ci-green: one commit at most" >&2; exit 2; }; rev="$1" ;;
  esac
  shift
done

command -v gh >/dev/null 2>&1 || { echo "ci-green: gh is not installed" >&2; exit 3; }
sha="$(git rev-parse --verify --quiet "${rev:-HEAD}^{commit}")" || { echo "ci-green: not a commit: ${rev:-HEAD}" >&2; exit 2; }

if [ "$clean" -eq 1 ] && [ -n "$(git status --porcelain)" ]; then
  echo "ci-green: uncommitted changes; commit and push first" >&2
  exit 1
fi

short="$(printf '%.9s' "$sha")"
if ! state="$(gh run list ${GITHUB_REPOSITORY:+--repo "$GITHUB_REPOSITORY"} --workflow "${CI_WORKFLOW:-ci.yml}" \
  --commit "$sha" --limit 1 --json status,conclusion \
  --jq 'if length == 0 then "none" else .[0] | "\(.status) \(.conclusion)" end' 2>/dev/null)"; then
  echo "ci-green: could not ask GitHub about $short (gh failed); not deploying on a guess" >&2
  exit 3
fi

if [ "$state" = "completed success" ]; then
  echo "ci-green: CI passed on $short"
  exit 0
fi
case "$state" in
  none) state="no run found" ;;
  completed*) state="finished: ${state#completed }" ;;
  *) state="not finished: ${state%% *}" ;;
esac
echo "ci-green: CI is not green on $short ($state); push and wait for it" >&2
exit 1
