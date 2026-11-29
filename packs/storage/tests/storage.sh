#!/usr/bin/env bash
# packs/storage/tests/storage.sh — archive-push, archive-pull, resources-sync and camera-ingest against stand-ins
# for sops, rclone and exiftool, offline. Nothing here reaches R2, a real store or a real key.
#
# Usage: ./packs/storage/tests/storage.sh
#
# Cases: (1) each tool answers --help · (2) usage errors exit 2 · (3) a secret that is not set exits 5 and names
# the command, before rclone runs · (4) archive-push: the keys reach rclone through its environment and never an
# argument, --dry-run uploads nothing, a push verifies, keeps the local copy and writes INDEX.md, --delete-local
# asks (no terminal means no) and --yes answers · (5) archive-pull: --search reads INDEX.md, a restore never
# overwrites · (6) resources-sync: --resync needs --yes
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
# SC2015: `ok` and `bad` never fail, so A && ok || bad is if-then-else here.
# SC2016: the backticks in the index line are literal.
# shellcheck disable=SC2015,SC2016
set -uo pipefail

cd -P "$(dirname "$0")/../../.." || exit 1
ROOT="$PWD"
BIN="$ROOT/packs/storage/bin"
command -v jq > /dev/null || { echo "jq is required" >&2; exit 1; }
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-storage-test.XXXXXX")" && pwd -P)"
. tests/home.sh
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
is()  { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
has() { if grep -qF -- "$1" "$2"; then ok "$3"; else bad "$3: no '$1' in $(head -c 300 "$2" | tr '\n' '|')"; fi; }
banner() { printf '\n%s\n' "== $1"; }

# stand-ins first on the PATH: sops prints "VALUE-<field>"; rclone logs its arguments and the R2 settings in its
# environment, answers an empty listing and "obscure" with a fixed word; exiftool does nothing
STUB="$WORK/stub"
mkdir -p "$STUB"
cat > "$STUB/sops" <<'STUBEOF'
#!/bin/sh
f="$(printf '%s' "$*" | sed -n 's/.*\["[^"]*"\]\["\([^"]*\)"\].*/\1/p')"
if [ -n "$f" ]; then echo "VALUE-$f"; else exit 1; fi
STUBEOF
cat > "$STUB/rclone" <<'STUBEOF'
#!/bin/sh
echo "ARGS: $*" >> "$STUB_LOG"
[ "$1" = obscure ] && { cat > /dev/null; echo obscured; exit 0; }
env | grep '^RCLONE_CONFIG_R2_' | sed 's/^/ENV: /' >> "$STUB_LOG"
case "$1" in
  lsjson) case "$*" in *--stat*) echo '{"Name":"x","IsDir":true}' ;; *) echo '[{"Path":"2026/x/f.txt","Size":3,"ModTime":"2026-11-01T10:00:00Z"}]' ;; esac ;;
esac
exit 0
STUBEOF
printf '#!/bin/sh\nexit 0\n' > "$STUB/exiftool"
chmod +x "$STUB/sops" "$STUB/rclone" "$STUB/exiftool"
export STUB_LOG="$WORK/rclone.log"
: > "$STUB_LOG"
export PATH="$STUB:$PATH"
export HOME="$WORK/home" CC_SECRETS_FILE="$WORK/secrets.yaml" SOPS_AGE_KEY_FILE="$WORK/age.txt"
export CC_ARCHIVE="$WORK/archive" CC_RESOURCES="$WORK/resources" CC_CAMERA="$WORK/camera"
mkdir -p "$HOME" "$CC_ARCHIVE/2026/x" "$CC_RESOURCES"
: > "$SOPS_AGE_KEY_FILE"
printf 'r2:\n    access_key_id: ENC[AES256_GCM,data:aa,type:str]\n    secret_access_key: ENC[AES256_GCM,data:bb,type:str]\n    endpoint: ENC[AES256_GCM,data:cc,type:str]\n    bucket: ENC[AES256_GCM,data:dd,type:str]\nr2-crypt:\n    password: ENC[AES256_GCM,data:ee,type:str]\n    salt: ENC[AES256_GCM,data:ff,type:str]\n' > "$WORK/secrets.yaml"
printf 'one\n' > "$CC_ARCHIVE/2026/x/f.txt"
run() { "$@" > "$WORK/out" 2> "$WORK/err" < /dev/null; return $?; }

banner "(1) --help"
for t in archive-push archive-pull resources-sync camera-ingest; do
  if run "$BIN/$t" --help && [ -s "$WORK/out" ]; then ok "$t --help"; else bad "$t --help"; fi
done

banner "(2) usage errors"
run "$BIN/archive-push"; is "$?" 2 "archive-push with no path"
run "$BIN/archive-push" --bogus x; is "$?" 2 "archive-push with an unknown flag"
run "$BIN/archive-pull"; is "$?" 2 "archive-pull with nothing to do"
run "$BIN/archive-pull" --search; is "$?" 2 "archive-pull --search with no text"
run "$BIN/resources-sync" --bogus; is "$?" 2 "resources-sync with an unknown flag"
run "$BIN/camera-ingest"; is "$?" 2 "camera-ingest with no card"
run "$BIN/camera-ingest" "$WORK" "Bad Name"; is "$?" 2 "camera-ingest: a shoot name that is not a slug"

banner "(3) a secret that is not set"
printf 'r2:\n    access_key_id:\n' > "$WORK/empty.yaml"
CC_SECRETS_FILE="$WORK/empty.yaml" run "$BIN/archive-push" --index-only; is "$?" 5 "archive-push: exit 5"
has "secrets set r2.access_key_id" "$WORK/err" "archive-push names the command"
CC_SECRETS_FILE="$WORK/empty.yaml" run "$BIN/resources-sync" --dry-run; is "$?" 5 "resources-sync: exit 5"
has "secrets set r2.access_key_id" "$WORK/err" "resources-sync names the command"
CC_SECRETS_FILE="$WORK/none.yaml" run "$BIN/archive-pull" 2027/y; is "$?" 5 "archive-pull with no store at all: exit 5"
is "$(wc -c < "$STUB_LOG" | tr -d ' ')" 0 "rclone never ran without a key"

banner "(4) archive-push"
run "$BIN/archive-push" "$CC_ARCHIVE/2026/x" --dry-run; is "$?" 0 "--dry-run"
has "ARGS: copy --dry-run $CC_ARCHIVE/2026/x r2:VALUE-bucket/archive/2026/x" "$STUB_LOG" "it asks rclone for a dry run to the bucket's archive/"
has "ENV: RCLONE_CONFIG_R2_ACCESS_KEY_ID=VALUE-access_key_id" "$STUB_LOG" "the key reaches rclone in its environment"
if grep '^ARGS:' "$STUB_LOG" | grep -q 'VALUE-\(access_key_id\|secret_access_key\)'; then bad "a key is on a command line"; else ok "no key is ever an argument"; fi
[ ! -e "$CC_ARCHIVE/INDEX.md" ] && ok "a dry run writes no index" || bad "INDEX.md after a dry run"
: > "$STUB_LOG"
run "$BIN/archive-push" "$CC_ARCHIVE/2026/x"; is "$?" 0 "a push"
has "ARGS: check --one-way $CC_ARCHIVE/2026/x" "$STUB_LOG" "it verifies with rclone check"
[ -f "$CC_ARCHIVE/2026/x/f.txt" ] && ok "the local copy is kept" || bad "the local copy is gone"
has '- `2026/x/f.txt`' "$CC_ARCHIVE/INDEX.md" "INDEX.md is rebuilt from the listing"
run "$BIN/archive-push" "$CC_ARCHIVE/2026/x" --delete-local; is "$?" 0 "--delete-local with no terminal"
[ -f "$CC_ARCHIVE/2026/x/f.txt" ] && ok "no terminal and no --yes: the local copy is kept" || bad "deleted without being asked"
run "$BIN/archive-push" "$CC_ARCHIVE/2026/x" --delete-local --yes; is "$?" 0 "--delete-local --yes"
[ ! -e "$CC_ARCHIVE/2026/x" ] && ok "--yes: the local copy is removed after the check" || bad "the local copy is still there"
run "$BIN/archive-push" "$WORK/outside"; is "$?" 2 "a path outside the archive is refused"

banner "(5) archive-pull"
run "$BIN/archive-pull" --search "f.txt"; is "$?" 0 "--search finds it"
has '2026/x/f.txt' "$WORK/out" "…and prints the index line"
run "$BIN/archive-pull" --search "no-such-thing"; is "$?" 1 "--search with no match: exit 1"
run "$BIN/archive-pull" 2026/x; is "$?" 0 "a restore"
has "ARGS: copy --checksum --progress r2:VALUE-bucket/archive/2026/x $CC_ARCHIVE/2026/x" "$STUB_LOG" "it copies from the bucket's archive/ to the same path"
mkdir -p "$CC_ARCHIVE/2026/x"
run "$BIN/archive-pull" 2026/x; is "$?" 2 "an existing destination is never overwritten"

banner "(6) resources-sync"
run "$BIN/resources-sync" --resync; is "$?" 2 "--resync without --yes"
has "--yes" "$WORK/err" "it says what to add"
: > "$STUB_LOG"
run "$BIN/resources-sync" --dry-run; is "$?" 0 "--dry-run"
has "ARGS: bisync $CC_RESOURCES rescrypt: --conflict-resolve newer" "$STUB_LOG" "a bisync with the crypt remote"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
