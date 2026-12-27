#!/usr/bin/env bash
# shard.sh — list this repository's test files, whole or split into shards to run side by side.
#
# Usage:
#   lib/ci/shard.sh N TOTAL        the tests of shard N of TOTAL (1 <= N <= TOTAL), one path per line
#   lib/ci/shard.sh --all          every test, one path per line (what the shards add up to)
#
# The tests are tests/*.sh and packs/*/tests/*.sh, except the helpers in SKIP below. Each has a
# weight, its expected seconds, from lib/ci/test-weights.txt ("seconds path"; "default
# seconds" sets the weight of a file not listed there, 5 if the file has no such line). The files
# are dealt out longest first, each to the shard with the least weight so far, so the shards come
# out near equal; a new test needs no entry anywhere and lands in exactly one shard. The result
# depends only on the file list and the weights, so every shard computes the same split.
#
# Run from the repository root, or from anywhere: the root is found from this script's location.
#
# Environment:
#   CI_WEIGHTS   the weights file (default: test-weights.txt beside this script)
#
# Exit codes: 0 listed · 2 bad argument
#
# bash 3.2: no arrays, no mapfile.
set -euo pipefail

# Helpers that are not tests, and tests that run on their own.
SKIP="tests/home.sh tests/first-hour.sh"

usage() { awk 'NR==1 {next} /^#/ {sub(/^# ?/, ""); print; next} {exit}' "$0"; }

all=0 n="" total=""
case "${1:-}" in
  -h | --help) usage; exit 0 ;;
  --all) all=1 ;;
  *)
    n="${1:-}" total="${2:-}"
    case "$n$total" in '' | *[!0-9]*) echo "shard: need N and TOTAL, two positive numbers (see --help)" >&2; exit 2 ;; esac
    [ "$n" -ge 1 ] && [ "$total" -ge 1 ] && [ "$n" -le "$total" ] || { echo "shard: N must be between 1 and TOTAL" >&2; exit 2; }
    ;;
esac

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
weights="${CI_WEIGHTS:-$here/test-weights.txt}"
[ -f "$weights" ] || weights=/dev/null

cd "$root"
files="$(for f in tests/*.sh packs/*/tests/*.sh; do
  [ -f "$f" ] || continue
  case " $SKIP " in *" $f "*) continue ;; esac
  echo "$f"
done)"
[ -n "$files" ] || { echo "shard: no tests found under $root" >&2; exit 2; }

if [ "$all" -eq 1 ]; then
  printf '%s\n' "$files" | sort
  exit 0
fi

# Longest first (ties by path), each to the lightest shard (ties to the lowest number). One stream:
# the weights file, a line of "@@@", then the test paths.
{ cat "$weights"; echo "@@@"; printf '%s\n' "$files"; } | awk -v total="$total" -v n="$n" '
  !listed && $0 == "@@@" { listed = 1; next }
  !listed {
    if ($0 ~ /^[ \t]*(#|$)/) next
    if ($1 == "default") dflt = $2 + 0; else w[$2] = $1 + 0
    next
  }
  { path[++count] = $0 }
  END {
    if (dflt == "") dflt = 5
    for (i = 1; i <= count; i++) wt[i] = (path[i] in w) ? w[path[i]] : dflt
    for (i = 1; i <= count; i++) {          # selection order: weight desc, path asc
      best = 0
      for (j = 1; j <= count; j++) {
        if (used[j]) continue
        if (best == 0 || wt[j] > wt[best] || (wt[j] == wt[best] && path[j] < path[best])) best = j
      }
      used[best] = 1
      s = 1
      for (k = 2; k <= total; k++) if (load[k] < load[s]) s = k
      load[s] += wt[best]
      if (s == n) out[++m] = path[best]
    }
    for (i = 1; i <= m; i++) print out[i]
  }' | sort
