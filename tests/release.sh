#!/usr/bin/env bash
# tests/release.sh — the release's markers agree, and the CHANGELOG is in release shape.
#
# Usage: ./tests/release.sh
#
# Checks, on this repository: (1) install.sh's VERSION, .template-version (vVERSION) and the core
# plugin's version in claude/.claude-plugin/plugin.json are one number · (2) the CHANGELOG's first
# release heading is `## [Unreleased]` and the one under it is `## [VERSION] — YYYY-MM-DD`, a real
# ISO date · (3) the compare links at the bottom: `[Unreleased]` runs from vVERSION to HEAD, and
# `[VERSION]` is there · (4) a migrations/vVERSION.sh, if there is one, is named in that release's
# CHANGELOG section. Then the same checks run on copies with one fault each, to show each is caught.
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-release-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
banner() { printf '\n%s\n' "== $1"; }

SEMVER='[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?'

# valid_date YYYY-MM-DD: the shape, and a day that exists (leap years included).
valid_date() {
  case "$1" in [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;; *) return 1 ;; esac
  local y="${1%%-*}" rest m d max
  rest="${1#*-}"; m="${rest%%-*}"; d="${rest#*-}"
  y=$((10#$y)); m=$((10#$m)); d=$((10#$d))
  [ "$m" -ge 1 ] && [ "$m" -le 12 ] || return 1
  case "$m" in
    1 | 3 | 5 | 7 | 8 | 10 | 12) max=31 ;;
    4 | 6 | 9 | 11) max=30 ;;
    *) if [ $((y % 4)) -eq 0 ] && { [ $((y % 100)) -ne 0 ] || [ $((y % 400)) -eq 0 ]; }; then max=29; else max=28; fi ;;
  esac
  [ "$d" -ge 1 ] && [ "$d" -le "$max" ]
}

# check <root>: prints one "ok …" or "FAIL …" line per problem found; returns the number of FAILs.
check() {
  local r="$1" n=0 iv tv pv head1 head2 ver date link
  say() { printf '%s\n' "$*"; }
  iv="$(sed -n 's/^VERSION="\(.*\)"$/\1/p' "$r/install.sh" | head -1)"
  tv="$(tr -d '[:space:]' < "$r/.template-version" 2> /dev/null)"
  pv="$(jq -r .version "$r/claude/.claude-plugin/plugin.json" 2> /dev/null)"
  if printf '%s' "$iv" | grep -Eqx "$SEMVER"; then say "ok   install.sh VERSION is $iv"; else say "FAIL install.sh VERSION '$iv' is not MAJOR.MINOR.PATCH"; n=$((n + 1)); fi
  if [ "$tv" = "v$iv" ]; then say "ok   .template-version $tv = install.sh VERSION"; else say "FAIL .template-version '$tv' is not v$iv"; n=$((n + 1)); fi
  if [ "$pv" = "$iv" ]; then say "ok   plugin.json version $pv = install.sh VERSION"; else say "FAIL plugin.json version '$pv' is not $iv"; n=$((n + 1)); fi

  head1="$(grep '^## \[' "$r/CHANGELOG.md" | sed -n 1p)"
  head2="$(grep '^## \[' "$r/CHANGELOG.md" | sed -n 2p)"
  if [ "$head1" = "## [Unreleased]" ]; then say "ok   the CHANGELOG starts with ## [Unreleased]"; else say "FAIL the CHANGELOG's first release heading is '$head1', not ## [Unreleased]"; n=$((n + 1)); fi
  ver="$(printf '%s' "$head2" | sed -En "s/^## \[($SEMVER)\] — .*/\1/p")"
  date="$(printf '%s' "$head2" | sed -En "s/^## \[[^]]+\] — ([0-9]{4}-[0-9]{2}-[0-9]{2})$/\1/p")"
  if [ "$ver" = "$iv" ]; then say "ok   the top release heading is [$ver]"; else say "FAIL the top release heading '$head2' is not [$iv]"; n=$((n + 1)); fi
  if [ -n "$date" ] && valid_date "$date"; then say "ok   its date is ISO: $date"; else say "FAIL the top release heading's date is not a real YYYY-MM-DD: '$head2'"; n=$((n + 1)); fi

  link="$(grep '^\[Unreleased\]: ' "$r/CHANGELOG.md" | head -1)"
  case "$link" in *"/compare/v$iv...HEAD"*) say "ok   [Unreleased] compares v$iv...HEAD" ;; *) say "FAIL the [Unreleased] link is '$link', not .../compare/v$iv...HEAD"; n=$((n + 1)) ;; esac
  if grep -q "^\[$iv\]: " "$r/CHANGELOG.md"; then say "ok   a [$iv] compare link is there"; else say "FAIL no [$iv]: link at the bottom of the CHANGELOG"; n=$((n + 1)); fi

  if [ -f "$r/migrations/v$iv.sh" ]; then
    if awk -v h="## [$iv]" 'index($0, h) == 1 {on = 1; next} /^## \[/ {on = 0} on' "$r/CHANGELOG.md" | grep -q "migrations/v$iv.sh"; then
      say "ok   migrations/v$iv.sh is named in the release's CHANGELOG section"
    else
      say "FAIL migrations/v$iv.sh exists but the [$iv] section does not name it"; n=$((n + 1))
    fi
  fi
  return "$n"
}

# run <label> <root>: run check, print what it said, count each line.
run() {
  local out line
  out="$(check "$2")"
  while IFS= read -r line; do
    case "$line" in
      ok\ *) ok "${line#ok   }" ;;
      FAIL\ *) bad "$1: ${line#FAIL }" ;;
    esac
  done <<EOF
$out
EOF
}

banner "(1)-(4) this repository"
run "repo" "$ROOT"

# --------------------------------------------------------------------------
# Faults: a copy of the five files with one thing wrong must be caught (the check reports a FAIL).
banner "(5) each fault is caught"
copy() { # copy <name>: a fresh copy of the files the check reads
  local d="$WORK/$1"
  mkdir -p "$d/claude/.claude-plugin" "$d/migrations"
  cp "$ROOT/install.sh" "$ROOT/.template-version" "$ROOT/CHANGELOG.md" "$d/"
  cp "$ROOT/claude/.claude-plugin/plugin.json" "$d/claude/.claude-plugin/"
  echo "$d"
}
caught() { # caught <description> <dir>
  local out
  out="$(check "$2")"
  if printf '%s\n' "$out" | grep -q '^FAIL '; then ok "caught: $1"; else bad "not caught: $1"; fi
}
iv="$(sed -n 's/^VERSION="\(.*\)"$/\1/p' "$ROOT/install.sh" | head -1)"
sedi() { local f="$1"; shift; sed "$@" "$f" > "$f.new" && mv "$f.new" "$f"; }

d="$(copy a)"; sedi "$d/install.sh" 's/^VERSION=".*"$/VERSION="9.9.9"/'; caught "install.sh VERSION differs" "$d"
d="$(copy b)"; echo v9.9.9 > "$d/.template-version"; caught ".template-version differs" "$d"
d="$(copy c)"; sedi "$d/claude/.claude-plugin/plugin.json" 's/"version": *"[^"]*"/"version": "9.9.9"/'; caught "plugin.json version differs" "$d"
d="$(copy e)"; sedi "$d/CHANGELOG.md" 's/^## \[Unreleased\]$/## [Next]/'; caught "no [Unreleased] heading on top" "$d"
d="$(copy f)"; sedi "$d/CHANGELOG.md" "s/^## \[$iv\] — .*/## [$iv] — 2026-13-45/"; caught "an impossible date" "$d"
d="$(copy g)"; sedi "$d/CHANGELOG.md" "s/^## \[$iv\] — .*/## [$iv] — 30 November 2026/"; caught "a date that is not ISO" "$d"
d="$(copy h)"; sedi "$d/CHANGELOG.md" "s/^## \[$iv\] — /## [0.0.1] — /"; caught "the top heading is another version" "$d"
d="$(copy i)"; sedi "$d/CHANGELOG.md" "/^\[$iv\]: /d"; caught "the compare link for the release is gone" "$d"
d="$(copy j)"; sedi "$d/CHANGELOG.md" 's#^\[Unreleased\]: .*#[Unreleased]: https://example.invalid/compare/v0.0.1...HEAD#'; caught "[Unreleased] compares the wrong release" "$d"
d="$(copy k)"; : > "$d/migrations/v$iv.sh"; caught "a migration the CHANGELOG does not name" "$d"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
