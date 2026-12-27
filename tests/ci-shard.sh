#!/usr/bin/env bash
# tests/ci-shard.sh — lib/ci/shard.sh, the script that lists the tests and deals them out into shards.
#
# Usage: ./tests/ci-shard.sh
#
# Checks: every test in the repository lands in exactly one shard for TOTAL = 1..6 and the shards
# add up to the whole list; the helpers are the only files left out; the weights file names only
# files that exist, none twice; and nothing a project's CI runs calls rg. Reads the repository, writes only in a
# temporary folder. Nothing reaches the network.
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SHARD="$ROOT/lib/ci/shard.sh"
WEIGHTS="$ROOT/lib/ci/test-weights.txt"
[ -x "$SHARD" ] || { echo "lib/ci/shard.sh is not executable" >&2; exit 1; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/cc-ci-shard-test.XXXXXX")"
. "$(dirname "$0")/home.sh"
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT

PASS=0
FAIL=0
ok() { printf '    ok   %s\n' "$1"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$1" >&2; FAIL=$((FAIL + 1)); }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3 (got '$1', want '$2')"; fi; }

# Every test file by its own glob, the helpers named here and not in shard.sh.
expected() {
  (cd "$1" && for f in tests/*.sh packs/*/tests/*.sh; do
    [ -f "$f" ] || continue
    case "$f" in tests/home.sh | tests/first-hour.sh) continue ;; esac
    echo "$f"
  done) | sort
}

printf '\nthe repository: every test in exactly one shard\n'
want="$(expected "$ROOT")"
if [ -n "$want" ]; then ok "there are tests ($(printf '%s\n' "$want" | wc -l | tr -d ' '))"; else bad "no tests found"; fi
is "$("$SHARD" --all)" "$want" "--all lists every test, and not tests/home.sh or tests/first-hour.sh"
t=1
while [ "$t" -le 6 ]; do
  got=""
  count=0
  n=1
  while [ "$n" -le "$t" ]; do
    part="$("$SHARD" "$n" "$t")" || bad "shard $n of $t failed"
    got="$got$part"$'\n'
    n=$((n + 1))
  done
  got="$(printf '%s' "$got" | sed '/^$/d' | sort)"
  count="$(printf '%s\n' "$got" | wc -l | tr -d ' ')"
  is "$count" "$(printf '%s\n' "$want" | wc -l | tr -d ' ')" "TOTAL=$t: the shards hold as many tests as there are, so none twice"
  is "$got" "$want" "TOTAL=$t: and they are the same files"
  t=$((t + 1))
done

printf '\nthe weights file\n'
stale=""
while read -r w p; do
  case "$w" in default) continue ;; esac
  printf '%s\n' "$want" | grep -qxF "$p" || stale="$stale $p"
done < <(grep -Ev '^[[:space:]]*(#|$)' "$WEIGHTS")
is "$stale" "" "it names only tests that exist"
dups="$(grep -Ev '^[[:space:]]*(#|$)' "$WEIGHTS" | awk '$1 != "default" {print $2}' | sort | uniq -d | tr '\n' ' ')"
is "$dups" "" "and names none twice"
# GitHub's hosted runners have no ripgrep, and in `if rg …; then` a missing command reads as no
# match, so a check written with rg passes in silence. Nothing a project's CI runs may call it (docs/CI.md, 13).
rg_calls="$(find "$ROOT/lib/ci" "$ROOT/templates" "$ROOT/packs" \
  \( -path '*/lib/ci/*' -o -path '*/templates/*/ci/*' -o -path '*/templates/scripts/*' \) \
  -type f -exec grep -EHn '(^|[[:space:];|&(`])rg[[:space:]]' {} + 2> /dev/null | grep -Ev ':[0-9]+:[[:space:]]*#' || true)"
is "$rg_calls" "" "nothing CI runs calls rg (the runners have none)"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
