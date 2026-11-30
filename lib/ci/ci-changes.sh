#!/usr/bin/env bash
# ci-changes.sh — decide whether a CI run needs its code jobs, or only a notes check.
#
# Usage (first job of a workflow, after a full-history checkout):
#   lib/ci/ci-changes.sh [--help]
#
# The rule: CI runs only what a commit can affect. HEAD is compared with the nearest commit that
# already has a green `ci` run and is an ancestor of HEAD (the nearest ancestor, not the parent).
# That makes a green run vouch for everything up to its commit: a commit after a red one is
# compared with the last green one, so it runs whatever the red one needed. If every file that
# changed since is notes or data, the code jobs are skipped and the run stays green, which is what
# lets lib/ci/ci-green.sh trust "CI is green on this commit" before a deploy.
#
# The green runs that count are this branch's and, when BASE_BRANCH names another branch, that
# branch's too: a pull request's first run has no green run of its own, but the commit it branched
# from on main usually has one, and it is an ancestor like any other.
#
# Everything runs (code=true) when there is nothing safe to compare with: no green run on this
# branch or its base that is an ancestor of HEAD, HEAD itself already green, gh failing or missing, no branch
# name, or a scheduled or by-hand run.
#
# Output, written to $GITHUB_OUTPUT (stdout when unset):
#   code=true|false   true: the workflow's code jobs run. The Markdown check runs either way.
#
# Which files are notes is the project's `.github/ci/config` (CI_SKIP and CI_KEEP, shell `case` globs
# matched against the path from the repo root, where `*` also crosses `/`; lib/ci/ci-lib.sh reads it):
#   CI_SKIP   notes or data; a commit touching only these runs no code jobs. Default: '*.md docs/*'
#   CI_KEEP   code, even when it matches CI_SKIP. KEEP wins: Markdown that a build, a test, a
#             command or a content collection reads is code. Default: src/* public/* content/*
#             test/* tests/* e2e/* lib/* bin/* scripts/*
# A variable set in the environment (a workflow step's `env:`) beats the config. A file matching
# neither list is code. To gate a second set of jobs (a `web` lane, say), copy the loop at the bottom:
# one more glob pair, one more output, one more `needs`/`if` on the jobs it gates.
#
# Where it is used: a workflow whose jobs have lanes, or one that cannot use a `paths` filter, such as
# this repository's own (a required check cannot be path-filtered). A project with one job uses a
# `paths` filter instead, which never starts a run for content (docs/CI.md, rule 3), and needs no
# `changes` job.
#
# Other environment:
#   CI_CONFIG            the config file, when it is not .github/ci/config at the repo root
#   EVENT                (github.event_name) schedule and workflow_dispatch run everything
#   BRANCH               (github.head_ref || github.ref_name) the branch whose green runs count
#   BASE_BRANCH          (github.base_ref || github.event.repository.default_branch) a second branch
#                        whose green runs count; unset or equal to BRANCH adds nothing
#   GITHUB_REPOSITORY    owner/name, passed to gh as --repo when set
#   CI_WORKFLOW          workflow file to look up, default ci.yml
#   CI_LIMIT             how many recent green runs to consider, default 30
#   GH_TOKEN             a token gh can use (${{ github.token }}; needs `permissions: actions: read`)
#
# Exit codes: 0 always when it could write the answer (a failure to compare means "run it all");
# 2 on a bad argument; 5 when CI_CONFIG names a file that is not there, or ci-lib.sh is not beside
# this script.
#
# bash 3.2: no arrays, no mapfile.
set -euo pipefail

case "${1:-}" in
  -h | --help) awk 'NR==1 {next} /^#/ {sub(/^# ?/, ""); print; next} {exit}' "$0"; exit 0 ;;
  "") ;;
  *) echo "ci-changes: unknown argument: $1" >&2; exit 2 ;;
esac

src="${BASH_SOURCE[0]}"
case "$src" in */*) here="$(cd "${src%/*}" && pwd)" ;; *) here="$(pwd)" ;; esac
[ -f "$here/ci-lib.sh" ] || { echo "ci-changes: ci-lib.sh is not beside this script ($here)" >&2; exit 5; }
# shellcheck source=ci-lib.sh
. "$here/ci-lib.sh"
ci_load_config
CI_WORKFLOW="${CI_WORKFLOW:-ci.yml}"
CI_LIMIT="${CI_LIMIT:-30}"
out="${GITHUB_OUTPUT:-/dev/stdout}"

run_all() {
  echo "ci-changes: $1; everything runs"
  printf 'code=true\n' >>"$out"
  exit 0
}

case "${EVENT:-push}" in schedule | workflow_dispatch) run_all "$EVENT run" ;; esac
[ -n "${BRANCH:-}" ] || run_all "no branch name"
command -v gh >/dev/null 2>&1 || run_all "gh is not installed"

head="$(git rev-parse HEAD)"

# Green runs of this branch, newest first. Of those that are ancestors of HEAD take the nearest
# (fewest commits to HEAD): any of them vouches for its own history, the nearest leaves the
# smallest diff. A gh failure leaves the list empty, which means run everything.
base=""
best=""
green_runs() {
  gh run list ${GITHUB_REPOSITORY:+--repo "$GITHUB_REPOSITORY"} --workflow "$CI_WORKFLOW" \
    --branch "$1" --status success --limit "$CI_LIMIT" --json headSha --jq '.[].headSha' 2>/dev/null || true
}
greens="$(green_runs "$BRANCH")"
if [ -n "${BASE_BRANCH:-}" ] && [ "$BASE_BRANCH" != "$BRANCH" ]; then
  greens="$greens $(green_runs "$BASE_BRANCH")"
fi
for sha in $greens; do
  git merge-base --is-ancestor "$sha" HEAD 2>/dev/null || continue
  n="$(git rev-list --count "$sha..HEAD" 2>/dev/null || true)"
  [ -n "$n" ] || continue
  if [ -z "$best" ] || [ "$n" -lt "$best" ]; then best="$n"; base="$sha"; fi
done
[ -n "$base" ] || run_all "no green run to compare with"
[ "$base" != "$head" ] || run_all "HEAD already has a green run"

code=false
# --no-renames: a file moved out of code into notes shows as a delete plus an add, so the code
# path counts.
while IFS= read -r f; do
  [ -n "$f" ] || continue
  if ci_is_code "$f"; then
    code=true
    break
  fi
done < <(git diff --name-only --no-renames "$base" HEAD)

echo "ci-changes: since $(printf '%.9s' "$base"): code=$code"
printf 'code=%s\n' "$code" >>"$out"
