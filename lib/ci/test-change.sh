#!/usr/bin/env bash
# test-change.sh — the Test-change: trailer check (docs/CI.md, "The pre-push gate"; docs/TESTING.md).
#
# Usage:
#   lib/ci/test-change.sh [BASE [HEAD]]
#
# A commit that modifies or deletes lines in an existing test file, a snapshot or a test config, or adds
# a skip, `.only`, todo or xfail, must carry a `Test-change: <why>` trailer: a real git trailer, in the
# last paragraph of the message (`git interpret-trailers --parse` must see it), with a value. Adding
# tests is free: a new file, or lines added to an old one, passes.
#
# Checks each commit in BASE..HEAD (merge commits are skipped) against its own diff, so a trailer on one
# commit does not cover the next. HEAD defaults to HEAD. With no BASE (a new branch, an all-zero "before"
# from a push event, a sha this clone does not have) the base is the merge-base of HEAD with origin/main,
# so only the branch's own commits are checked; with no origin/main, every commit.
#
# A test file is one under test/, tests/, e2e/ or __tests__/ (at any depth), one named *.test.* or
# *.spec.* or *Tests.swift, a snapshot (*.snap, __snapshots__/), or a vitest, playwright or jest config.
#
# Prints each offending commit and file. Run by the pre-push gate on the pushed range and by CI as the
# first step of the check job, which needs `fetch-depth: 0` to see each commit's parent. It is the real
# gate: a squash merge or `--no-verify` can get past the hook.
#
# Exit codes: 0 every commit passes · 1 one or more need a trailer · 2 usage, or not a commit
#
# bash 3.2: no arrays, no mapfile.
set -euo pipefail

case "${1:-}" in
  -h | --help) awk 'NR==1 {next} /^#/ {sub(/^# ?/, ""); print; next} {exit}' "$0"; exit 0 ;;
esac
[ $# -le 2 ] || { echo "usage: test-change.sh [BASE [HEAD]]" >&2; exit 2; }
base="${1:-}"
head="${2:-HEAD}"
git rev-parse --verify -q "$head^{commit}" >/dev/null || { echo "test-change: $head is not a commit" >&2; exit 2; }

# A test file, by path.
is_test_path() {
  case "$1" in
    test/* | tests/* | Tests/* | e2e/* | __tests__/* | */test/* | */tests/* | */Tests/* | */e2e/* | */__tests__/*) return 0 ;;
    *.test.* | *.spec.* | *Tests.swift) return 0 ;;
    __snapshots__/* | */__snapshots__/* | *.snap) return 0 ;;
    vitest*.config.* | playwright*.config.* | jest*.config.* | */vitest*.config.* | */playwright*.config.* | */jest*.config.*) return 0 ;;
  esac
  return 1
}

if [ -z "$base" ] || [ "${base//0/}" = "" ] || ! git rev-parse --verify -q "$base^{commit}" >/dev/null; then
  base="$(git merge-base "$head" origin/main 2>/dev/null || true)"
fi
if [ -n "$base" ]; then range="$base..$head"; else range="$head"; fi

# What an added line may not do without a trailer: skip, focus, defer or expect failure (vitest, jest,
# Playwright, pytest, XCTest, Swift Testing).
SKIP_RE='\.(skip|only|todo|fixme|skipIf|runIf)\b|(^|[^A-Za-z_])(xit|xdescribe|xtest|fit|fdescribe)\(|@pytest\.mark\.(skip|skipif|xfail)|pytest\.(skip|xfail)\(|XCTSkip|\.disabled'

# True when commit $1's message has a Test-change trailer with a value.
has_trailer() {
  git log -1 --format=%B "$1" | git interpret-trailers --parse |
    sed -n 's/^[Tt]est-[Cc]hange:[[:space:]]*//p' | grep '[^[:space:]]' >/dev/null
}

bad=0
for c in $(git rev-list --no-merges --reverse "$range"); do
  # One line per changed test file. --no-renames shows a moved test as a delete plus an add, so a move
  # needs a trailer too. --root lets the first commit of a history be read.
  files=""
  while IFS=$'\t' read -r st path; do
    [ -n "$path" ] || continue
    is_test_path "$path" || continue
    case "$st" in
      D) files="$files$path (deleted)"$'\n' ;;
      M)
        # Deleted lines ("-" for a binary file).
        del="$(git diff-tree --no-commit-id -r --no-renames --numstat "$c" -- "$path" | cut -f2)"
        if [ "$del" = "-" ] || [ "${del:-0}" -gt 0 ]; then files="$files$path"$'\n'; continue; fi ;;
    esac
    # Weakening by addition: a new skip, `.only`, todo or xfail deletes no line, so added lines are read too.
    case "$st" in
      A | M)
        if git diff-tree --no-commit-id -r --no-renames -p -U0 "$c" -- "$path" | grep -E '^\+[^+]' |
          grep -qE "$SKIP_RE"; then files="$files$path (adds a skip or .only)"$'\n'; fi ;;
    esac
  done < <(git diff-tree --no-commit-id -r --no-renames --root --name-status "$c")
  [ -n "$files" ] || continue
  has_trailer "$c" && continue
  bad=1
  printf 'test-change: %s "%s" changes existing tests and has no Test-change: trailer\n' \
    "$(git rev-parse --short=9 "$c")" "$(git log -1 --format=%s "$c")" >&2
  printf '%s' "$files" | sed 's/^/    /' >&2
done
if [ "$bad" -ne 0 ]; then
  echo "test-change: add Test-change: <why the test had to change> to each commit's last paragraph, in the same block as" >&2
  echo "  any Co-Authored-By line (no blank line between them), or git does not read it as a trailer" >&2
  exit 1
fi
echo "test-change: ok ($range)"
