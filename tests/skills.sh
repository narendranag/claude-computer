#!/usr/bin/env bash
# tests/skills.sh — every skill is well formed, and a skill built from a document is in step with it.
#
# Usage: ./tests/skills.sh
#
# Cases: (1) every SKILL.md under claude/skills and packs/*/plugin/skills has front matter with a `name`
# equal to its folder and a non-empty `description` · (2) a skill with `built_from:` names a file that
# exists, and `built_from_sha256:` is that file's sha256, else "rebuild the <name> skill from <doc> and
# update built_from_sha256" · (3) the checks catch a bad skill (a throwaway tree with a missing or
# wrong name, no description, a missing document, a stale hash and no hash)
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}. Offline.
# SC2015: `ok` and `bad` never fail.
# shellcheck disable=SC2015
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
REPO="$PWD"

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }

# sha256 <file>: the file's sha256, hex.
sha256() {
  if command -v sha256sum > /dev/null; then sha256sum "$1" | awk '{print $1}'; else shasum -a 256 "$1" | awk '{print $1}'; fi
}

# fm_value <file> <key>: the value of a top-level key in the file's front matter ("" when absent).
fm_value() {
  awk -v k="$2" '
    NR == 1 { if ($0 != "---") exit; next }
    $0 == "---" { exit }
    index($0, k ":") == 1 { v = substr($0, length(k) + 2); sub(/^[ \t]+/, "", v); sub(/[ \t\r]+$/, "", v); print v; exit }
  ' "$1"
}

# check_tree <root>: check every skill under <root>/claude/skills and <root>/packs/*/plugin/skills;
# prints each problem to stderr, returns 1 on any. Sets CHECKED to the number of skills seen.
check_tree() {
  local root="$1" f rel dir name desc bf want have n=0 bad_n=0
  while IFS= read -r f; do
    n=$((n + 1))
    rel="${f#"$root"/}"
    dir="$(basename "$(dirname "$f")")"
    name="$(fm_value "$f" name)"
    desc="$(fm_value "$f" description)"
    [ -n "$name" ] || { echo "$rel: front matter has no name" >&2; bad_n=$((bad_n + 1)); }
    if [ -n "$name" ] && [ "$name" != "$dir" ]; then
      echo "$rel: name '$name' is not its folder '$dir'" >&2; bad_n=$((bad_n + 1))
    fi
    [ -n "$desc" ] || { echo "$rel: front matter has no description" >&2; bad_n=$((bad_n + 1)); }
    bf="$(fm_value "$f" built_from)"
    if [ -n "$bf" ]; then
      want="$(fm_value "$f" built_from_sha256)"
      if [ ! -f "$root/$bf" ]; then
        echo "$rel: built_from $bf does not exist" >&2; bad_n=$((bad_n + 1))
      elif [ -z "$want" ]; then
        echo "$rel: built_from without built_from_sha256: rebuild the ${name:-$dir} skill from $bf and add its hash" >&2; bad_n=$((bad_n + 1))
      else
        have="$(sha256 "$root/$bf")"
        if [ "$have" != "$want" ]; then
          echo "rebuild the ${name:-$dir} skill from $bf and update built_from_sha256 (the document is now $have, the skill was built from $want)" >&2
          bad_n=$((bad_n + 1))
        fi
      fi
    fi
  done < <(find "$root/claude/skills" "$root"/packs/*/plugin/skills -name SKILL.md 2> /dev/null | sort)
  CHECKED="$n"
  [ "$bad_n" = 0 ]
}

if check_tree "$REPO"; then
  ok "all $CHECKED skills have a name equal to their folder and a description, and none is out of step with its document"
else
  bad "a skill in the repo is malformed or out of step with its document (see above)"
fi
[ "${CHECKED:-0}" -gt 0 ] && ok "skills were found" || bad "no skills were found"

# The checks catch what they should.
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/t/docs" "$T/t/claude/skills/"{good,nodesc,stale,noname,wrongname,nodoc,nohash} "$T/t/packs/p/plugin/skills/packgood" "$T/t/packs/p/plugin/skills/packbad"
printf 'the document\n' > "$T/t/docs/DOC.md"
sum="$(sha256 "$T/t/docs/DOC.md")"
printf -- '---\nname: good\ndescription: ok\nbuilt_from: docs/DOC.md\nbuilt_from_sha256: %s\n---\n' "$sum" > "$T/t/claude/skills/good/SKILL.md"
printf -- '---\nname: nodesc\ndescription:\n---\n' > "$T/t/claude/skills/nodesc/SKILL.md"
printf -- '---\ndescription: x\n---\n' > "$T/t/claude/skills/noname/SKILL.md"
printf -- '---\nname: other\ndescription: x\n---\n' > "$T/t/claude/skills/wrongname/SKILL.md"
printf -- '---\nname: stale\ndescription: x\nbuilt_from: docs/DOC.md\nbuilt_from_sha256: %s\n---\n' "$(printf 'older\n' | shasum -a 256 | awk '{print $1}')" > "$T/t/claude/skills/stale/SKILL.md"
printf -- '---\nname: nodoc\ndescription: x\nbuilt_from: docs/GONE.md\nbuilt_from_sha256: %s\n---\n' "$sum" > "$T/t/claude/skills/nodoc/SKILL.md"
printf -- '---\nname: nohash\ndescription: x\nbuilt_from: docs/DOC.md\n---\n' > "$T/t/claude/skills/nohash/SKILL.md"
printf -- '---\nname: packgood\ndescription: ok\n---\n' > "$T/t/packs/p/plugin/skills/packgood/SKILL.md"
printf -- '---\nname: packbad\n---\n' > "$T/t/packs/p/plugin/skills/packbad/SKILL.md"
err="$(check_tree "$T/t" 2>&1 > /dev/null)"; rc=$?
[ "$rc" = 1 ] && ok "a bad tree fails" || bad "a bad tree passed"
case "$err" in *"rebuild the stale skill from docs/DOC.md and update built_from_sha256"*) ok "a stale hash says to rebuild the skill and update the hash" ;; *) bad "stale message missing: $err" ;; esac
case "$err" in *"nodesc/SKILL.md: front matter has no description"*) ok "an empty description is named" ;; *) bad "missing-description message: $err" ;; esac
case "$err" in *"noname/SKILL.md: front matter has no name"*) ok "a missing name is named" ;; *) bad "missing-name message: $err" ;; esac
case "$err" in *"wrongname/SKILL.md: name 'other' is not its folder 'wrongname'"*) ok "a name that is not the folder is named" ;; *) bad "wrong-name message: $err" ;; esac
case "$err" in *"nodoc/SKILL.md: built_from docs/GONE.md does not exist"*) ok "a missing document is named" ;; *) bad "missing-document message: $err" ;; esac
case "$err" in *"nohash/SKILL.md: built_from without built_from_sha256"*) ok "a missing hash is named" ;; *) bad "missing-hash message: $err" ;; esac
case "$err" in *"packbad/SKILL.md: front matter has no description"*) ok "a pack's skill is checked too" ;; *) bad "pack skill not checked: $err" ;; esac
case "$err" in *"claude/skills/good/"* | *"packgood"* | *"the good skill"*) bad "a good skill was flagged: $err" ;; *) ok "a fresh skill and a plain pack skill are not flagged" ;; esac

printf '%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
