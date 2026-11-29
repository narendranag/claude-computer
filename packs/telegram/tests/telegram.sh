#!/usr/bin/env bash
# packs/telegram/tests/telegram.sh — tg-send against a stand-in curl and sops, offline. Nothing here reaches
# Telegram, a real store or a real key. (The channel `notify --urgent` uses is in tests/packs.sh.)
#
# Usage: ./packs/telegram/tests/telegram.sh
#
# Cases: (1) --help · (2) no text and empty text are usage errors (exit 2) · (3) --dry-run prints the
# message with the host's name and needs no secrets · (4) a secret that is not set exits 5 and names the
# command, before any request · (5) the token goes to curl on stdin and never in an argument, text from an
# argument or a pipe · (6) Telegram refusing a message is exit 1 and says why · (7) a long message is cut
# at 4,096 characters
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
# SC2015: `ok` and `bad` never fail, so A && ok || bad is if-then-else here.
# shellcheck disable=SC2015
set -uo pipefail

cd -P "$(dirname "$0")/../../.." || exit 1
ROOT="$PWD"
BIN="$ROOT/packs/telegram/bin"
command -v jq > /dev/null || { echo "jq is required" >&2; exit 1; }
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-telegram-test.XXXXXX")" && pwd -P)"
. tests/home.sh
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
is()  { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
has() { if grep -qF -- "$1" "$2"; then ok "$3"; else bad "$3: no '$1' in $(head -c 300 "$2" | tr '\n' '|')"; fi; }
banner() { printf '\n%s\n' "== $1"; }

# stand-ins first on the PATH: sops prints "VALUE-<field>" for a secret; curl logs its arguments and stdin, and
# answers with what $STUB_REPLY says
STUB="$WORK/stub"
mkdir -p "$STUB"
cat > "$STUB/sops" <<'STUBEOF'
#!/bin/sh
case "$*" in *'["telegram"]["token"]'*) echo "VALUE-token" ;; *'["telegram"]["chat_id"]'*) echo "VALUE-chat" ;; *) exit 1 ;; esac
STUBEOF
cat > "$STUB/curl" <<'STUBEOF'
#!/bin/sh
echo "ARGS: $*" >> "$STUB_LOG"
sed 's/^/STDIN: /' >> "$STUB_LOG"
if [ -n "$STUB_REPLY" ]; then printf '%s' "$STUB_REPLY"; else printf '{"ok":true}'; fi
STUBEOF
chmod +x "$STUB/sops" "$STUB/curl"
export STUB_LOG="$WORK/curl.log" STUB_REPLY=""
: > "$STUB_LOG"
export PATH="$STUB:$PATH"
export HOME="$WORK/home" CC_SECRETS_FILE="$WORK/secrets.yaml" SOPS_AGE_KEY_FILE="$WORK/age.txt"
mkdir -p "$HOME"
: > "$SOPS_AGE_KEY_FILE"
printf 'telegram:\n    token: ENC[AES256_GCM,data:aa,type:str]\n    chat_id: ENC[AES256_GCM,data:bb,type:str]\n' > "$WORK/secrets.yaml"
run() { "$@" > "$WORK/out" 2> "$WORK/err" < /dev/null; return $?; }

banner "(1) --help"
if run "$BIN/tg-send" --help && [ -s "$WORK/out" ]; then ok "tg-send --help"; else bad "tg-send --help"; fi

banner "(2) usage errors"
run "$BIN/tg-send"; is "$?" 2 "no text, no pipe"
run "$BIN/tg-send" "   "; is "$?" 2 "text of only spaces"

banner "(3) --dry-run"
run "$BIN/tg-send" --dry-run "backup finished"; is "$?" 0 "--dry-run"
has "backup finished" "$WORK/out" "it prints the message"
case "$(cat "$WORK/out")" in "["*"] backup finished") ok "prefixed with the host's name" ;; *) bad "no host prefix: $(cat "$WORK/out")" ;; esac
CC_SECRETS_FILE="$WORK/none.yaml" run "$BIN/tg-send" --dry-run "no secrets needed"; is "$?" 0 "--dry-run needs no secrets"
is "$(wc -c < "$STUB_LOG" | tr -d ' ')" 0 "--dry-run made no request"

banner "(4) a secret that is not set"
printf 'telegram:\n    token:\n    chat_id:\n' > "$WORK/empty.yaml"
CC_SECRETS_FILE="$WORK/empty.yaml" run "$BIN/tg-send" "hello"; is "$?" 5 "exit 5"
has "secrets set telegram.token" "$WORK/err" "it names the command"
is "$(wc -c < "$STUB_LOG" | tr -d ' ')" 0 "no request was made without a token"

banner "(5) the token goes on stdin, never in an argument"
run "$BIN/tg-send" "from an argument"; is "$?" 0 "send"
has "botVALUE-token/sendMessage" "$STUB_LOG" "the token is in the URL curl reads from stdin"
if grep '^ARGS:' "$STUB_LOG" | grep -q 'VALUE-token'; then bad "the token is on a command line"; else ok "the token is never an argument"; fi
has "chat_id=VALUE-chat" "$STUB_LOG" "the chat id is sent"
has "from an argument" "$STUB_LOG" "the text is sent"
printf 'one\ntwo\n' | "$BIN/tg-send" > "$WORK/out" 2> "$WORK/err"; is "$?" 0 "send from a pipe"
has "text=[" "$STUB_LOG" "the pipe's text is sent with the host prefix"

banner "(6) Telegram says no"
STUB_REPLY='{"ok":false,"description":"chat not found"}' run "$BIN/tg-send" "hello"; is "$?" 1 "exit 1"
has "telegram: chat not found" "$WORK/err" "it says why"

banner "(7) a long message is cut at 4,096 characters"
: > "$STUB_LOG"
long="$(printf 'x%.0s' $(seq 1 5000))"
run "$BIN/tg-send" --dry-run "$long"; is "$(wc -c < "$WORK/out" | tr -d ' ')" 4097 "4,096 characters and the newline"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
