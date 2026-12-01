#!/usr/bin/env bash
# tests/ci-shard.sh — lib/ci/shard.sh, the script that deals the tests out to CI's shards, and the
# workflow that uses it.
#
# Usage: ./tests/ci-shard.sh
#
# Checks: every test in the repository lands in exactly one shard for TOTAL = 1..6 and the shards
# add up to the whole list; the helpers are the only files left out; a file added later is picked up
# with no entry anywhere (on a copy of the script in a throwaway tree); the weights steer the split
# and an unlisted file gets the default; the split is the same on every run; bad arguments exit 2;
# the weights file names only files that exist; and the workflow's matrix has as many shards as
# the number it passes to the script, with a `tests` job that needs them. Reads the repository,
# writes only in a temporary folder. Nothing reaches the network.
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
bad_lines="$(grep -Ev '^[[:space:]]*(#|$)' "$WEIGHTS" | grep -Evc '^([0-9]+(\.[0-9]+)? [^ ]+|default [0-9]+(\.[0-9]+)?)$')"
is "$bad_lines" "0" "every line is 'seconds path'"
# Greedy dealing keeps the heaviest and lightest shard within one test's weight of each other.
loads="$(n=1; while [ "$n" -le 4 ]; do "$SHARD" "$n" 4 | awk -v w="$WEIGHTS" '
  BEGIN { while ((getline l < w) > 0) { if (l ~ /^[ \t]*(#|$)/) continue; split(l, a, " "); if (a[1] == "default") d = a[2]; else m[a[2]] = a[1] } if (d == "") d = 5 }
  { s += ($0 in m) ? m[$0] : d } END { print s + 0 }'; n=$((n + 1)); done)"
spread="$(printf '%s\n' "$loads" | sort -n | awk 'NR==1 {lo=$1} {hi=$1} END {print hi - lo}')"
heaviest="$(grep -Ev '^[[:space:]]*(#|$)' "$WEIGHTS" | awk '$1 != "default" && $1 > h {h = $1} END {print h + 0}')"
if awk -v s="$spread" -v h="$heaviest" 'BEGIN {exit !(s <= h)}'; then ok "four shards: the weights differ by $spread s at most (heaviest test $heaviest s)"; else bad "four shards differ by $spread s, more than the heaviest test ($heaviest s)"; fi

printf '\na throwaway tree: a new test is picked up\n'
T="$WORK/tree"
mkdir -p "$T/lib/ci" "$T/tests" "$T/packs/p/tests"
cp "$SHARD" "$T/lib/ci/shard.sh"
for f in tests/a.sh tests/b.sh tests/home.sh tests/first-hour.sh packs/p/tests/c.sh; do : > "$T/$f"; done
printf '# weights\ndefault 5\n10 tests/a.sh\n10 tests/b.sh\n' > "$T/lib/ci/test-weights.txt"
S="$T/lib/ci/shard.sh"
is "$("$S" --all | tr '\n' ' ')" "packs/p/tests/c.sh tests/a.sh tests/b.sh " "the helpers are left out, a pack's test is in"
is "$("$S" 1 2 | tr '\n' ' ')" "packs/p/tests/c.sh tests/a.sh " "the two heavy tests go apart (shard 1, with the unlisted test at the default weight)"
is "$("$S" 2 2 | tr '\n' ' ')" "tests/b.sh " "(shard 2)"
: > "$T/tests/new.sh"
: > "$T/packs/p/tests/new-pack.sh"
seen=0
for n in 1 2 3; do
  seen=$((seen + $("$S" "$n" 3 | grep -cxE 'tests/new.sh|packs/p/tests/new-pack.sh')))
done
is "$seen" "2" "a new tests/*.sh and a new pack test each land in one of three shards"
is "$("$S" --all | grep -c .)" "5" "and --all counts them"
rm "$T/tests/new.sh" "$T/packs/p/tests/new-pack.sh"
printf 'default 100\n10 tests/a.sh\n' > "$T/lib/ci/test-weights.txt"
is "$("$S" 3 3)" "tests/a.sh" "a default of 100 s outweighs a listed 10 s: the unlisted tests spread first, the listed one goes last"
is "$(CI_WEIGHTS=/nonexistent "$S" --all | grep -c .)" "3" "a missing weights file is fine: every test still has the default"
first="$("$S" 2 3)"
is "$("$S" 2 3)" "$first" "the same call twice gives the same list"

printf '\nbad arguments\n'
for args in "" "0 4" "5 4" "1 0" "a b" "1" "-1 3"; do
  # shellcheck disable=SC2086
  "$S" $args > /dev/null 2>&1
  is "$?" "2" "shard.sh $args: exit 2"
done
if "$S" --help | grep -q 'Usage:'; then ok "--help prints the usage"; else bad "--help has no usage"; fi

printf '\nthe workflow\n'
if command -v ruby > /dev/null; then
  chk="$(ruby -ryaml -e '
    y = YAML.load_file(ARGV[0]); j = y["jobs"]
    shard = j["shard"]; tests = j["tests"]
    n = shard["strategy"]["matrix"]["shard"].length
    puts "shards #{n} #{shard["env"]["SHARDS"]}"
    puts "tests-needs #{Array(tests["needs"]).sort.join(",")}"
    puts "tests-always #{tests["if"]}"
    puts "shard-gated #{shard["if"] == j["shellcheck"]["if"]}"
    puts "shard-needs #{Array(shard["needs"]).join(",")}"
  ' "$ROOT/.github/workflows/ci.yml" 2>&1)"
  is "$(printf '%s\n' "$chk" | awk '$1 == "shards" {print ($2 == $3) ? "same" : "differ"}')" "same" "the matrix has as many shards as the SHARDS the script is given"
  is "$(printf '%s\n' "$chk" | awk '$1 == "tests-needs" {print $2}')" "changes,shard" "the tests job needs changes and the shards"
  is "$(printf '%s\n' "$chk" | awk '$1 == "tests-always" {print $2}')" "always()" "and runs even when the shards were skipped"
  is "$(printf '%s\n' "$chk" | awk '$1 == "shard-gated" {print $2}')" "true" "the shards are gated on changes exactly as shellcheck is"
  is "$(printf '%s\n' "$chk" | awk '$1 == "shard-needs" {print $2}')" "changes" "and need changes"
  n="$(printf '%s\n' "$chk" | awk '$1 == "shards" {print $2}')"
  empty=0
  i=1
  while [ "$i" -le "${n:-0}" ]; do
    [ -n "$("$SHARD" "$i" "$n")" ] || empty=$((empty + 1))
    i=$((i + 1))
  done
  is "$empty" "0" "no shard of the workflow's size (${n:-?}) is empty"
else
  bad "ruby is missing: the workflow was not checked"
fi

# GitHub's hosted runners have no ripgrep, and in `if rg …; then` a missing command reads as no
# match, so a check written with rg passes in silence. Nothing CI runs may call it (docs/CI.md, 13).
rg_calls="$(find "$ROOT/.github/workflows" "$ROOT/lib/ci" "$ROOT/templates" "$ROOT/packs" \
  \( -path '*/.github/workflows/*' -o -path '*/lib/ci/*' -o -path '*/templates/*/ci/*' -o -path '*/templates/scripts/*' \) \
  -type f 2> /dev/null | xargs grep -EHn '(^|[[:space:];|&(`])rg[[:space:]]' 2> /dev/null | grep -Ev ':[0-9]+:[[:space:]]*#' || true)"
is "$rg_calls" "" "nothing CI runs calls rg (the runners have none)"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
