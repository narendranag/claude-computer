#!/usr/bin/env bash
# packs/research/tests/research.sh — tavily, exa and firecrawl against a stand-in curl and sops, offline; browse's
# usage errors. Nothing here reaches the network, a real store or a real key.
#
# Usage: ./packs/research/tests/research.sh
#
# Cases: (1) each tool answers --help · (2) no query or no URL is a usage error (exit 2) · (3) a secret that is
# not set exits 5 and says which command sets it, before any request · (4) each tool sends its key in a header
# and never in an argument, and prints the answer as markdown · (5) --json prints the raw response · (6) browse
# refuses a profile name that is not plain, and two modes at once
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
# SC2015: `ok` and `bad` never fail, so A && ok || bad is if-then-else here.
# shellcheck disable=SC2015
set -uo pipefail

cd -P "$(dirname "$0")/../../.." || exit 1
ROOT="$PWD"
BIN="$ROOT/packs/research/bin"
command -v jq > /dev/null || { echo "jq is required" >&2; exit 1; }
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-research-test.XXXXXX")" && pwd -P)"
. tests/home.sh
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
is()  { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
has() { if grep -qF -- "$1" "$2"; then ok "$3"; else bad "$3: no '$1' in $(head -c 300 "$2" | tr '\n' '|')"; fi; }
banner() { printf '\n%s\n' "== $1"; }

# stand-ins first on the PATH: sops prints "KEY-<name>" for a secret, curl logs what it was given and
# answers with a canned response chosen by the URL
STUB="$WORK/stub"
mkdir -p "$STUB"
cat > "$STUB/sops" <<'STUBEOF'
#!/bin/sh
# sops decrypt --extract '["name"]["field"]' FILE
case "$*" in *'["tavily"]'*) echo "KEY-tavily" ;; *'["exa"]'*) echo "KEY-exa" ;; *'["firecrawl"]'*) echo "KEY-firecrawl" ;; *) exit 1 ;; esac
STUBEOF
cat > "$STUB/curl" <<'STUBEOF'
#!/bin/sh
echo "ARGS: $*" >> "$STUB_LOG"
cat >> "$STUB_LOG"
for a in "$@"; do url="$a"; done
case "$url" in
  *tavily*) printf '{"answer":"The answer.","results":[{"title":"A page","url":"https://example.com/a","content":"About it."}]}' ;;
  *exa.ai*) printf '{"results":[{"title":"An exa page","url":"https://example.com/b","text":"Some text."}]}' ;;
  *firecrawl*) printf '{"data":{"markdown":"# Scraped\\n\\nBody."}}' ;;
  *) exit 22 ;;
esac
STUBEOF
chmod +x "$STUB/sops" "$STUB/curl"
export STUB_LOG="$WORK/curl.log"
: > "$STUB_LOG"
export PATH="$STUB:$PATH"
export HOME="$WORK/home" CC_SECRETS_FILE="$WORK/secrets.yaml" SOPS_AGE_KEY_FILE="$WORK/age.txt"
mkdir -p "$HOME"
: > "$SOPS_AGE_KEY_FILE"
printf 'tavily:\n    api_key: ENC[AES256_GCM,data:aa,type:str]\nexa:\n    api_key: ENC[AES256_GCM,data:bb,type:str]\nfirecrawl:\n    api_key: ENC[AES256_GCM,data:cc,type:str]\n' > "$WORK/secrets.yaml"
run() { "$@" > "$WORK/out" 2> "$WORK/err" < /dev/null; return $?; }

banner "(1) --help"
for t in tavily exa firecrawl browse; do
  if run "$BIN/$t" --help && [ -s "$WORK/out" ]; then ok "$t --help"; else bad "$t --help"; fi
done

banner "(2) usage errors"
run "$BIN/tavily"; is "$?" 2 "tavily with no query"
run "$BIN/exa"; is "$?" 2 "exa with no query"
run "$BIN/firecrawl"; is "$?" 2 "firecrawl with no URL"
run "$BIN/tavily" --bogus x; is "$?" 2 "tavily with an unknown flag"

banner "(3) a secret that is not set"
printf 'tavily:\n    api_key:\nexa:\nfirecrawl:\n' > "$WORK/empty.yaml"
for t in tavily exa firecrawl; do
  arg=query; [ "$t" = firecrawl ] && arg=https://example.com
  CC_SECRETS_FILE="$WORK/empty.yaml" run "$BIN/$t" "$arg"; is "$?" 5 "$t: exit 5"
  has "secrets set $t.api_key" "$WORK/err" "$t: names the command"
done
is "$(wc -c < "$STUB_LOG" | tr -d ' ')" 0 "no request was made without a key"
CC_SECRETS_FILE="$WORK/none.yaml" run "$BIN/tavily" q; is "$?" 5 "no store at all: exit 5"

banner "(4) the key goes in a header, the answer comes out as markdown"
run "$BIN/tavily" "what is it" -n 3; is "$?" 0 "tavily"
has "**Answer:** The answer." "$WORK/out" "tavily prints the answer"
has "## [A page](https://example.com/a)" "$WORK/out" "…and each result as a link"
run "$BIN/exa" "like this"; is "$?" 0 "exa"
has "## [An exa page](https://example.com/b)" "$WORK/out" "exa prints its results"
run "$BIN/firecrawl" https://example.com/page; is "$?" 0 "firecrawl"
has "# Scraped" "$WORK/out" "firecrawl prints the page"
has "Authorization: Bearer KEY-tavily" "$STUB_LOG" "tavily's key is in a header"
has "x-api-key: KEY-exa" "$STUB_LOG" "exa's key is in a header"
has "Authorization: Bearer KEY-firecrawl" "$STUB_LOG" "firecrawl's key is in a header"
if grep '^ARGS:' "$STUB_LOG" | grep -q 'KEY-'; then bad "a key is on a command line"; else ok "no key is ever an argument"; fi

banner "(5) --json"
run "$BIN/tavily" q --json; is "$(jq -r '.answer' "$WORK/out")" "The answer." "tavily --json is the raw response"
run "$BIN/firecrawl" https://example.com --json; is "$(jq -r '.data.markdown' "$WORK/out" | head -1)" "# Scraped" "firecrawl --json is the raw response"

banner "(6) browse's own checks"
command -v uv > /dev/null && {
  if run "$BIN/browse" https://example.com --profile "Bad Name"; then bad "browse accepted a bad profile name"; else ok "a profile name that is not plain is refused"; fi
  run "$BIN/browse" https://example.com --pdf --screenshot; is "$?" 2 "two modes at once is a usage error"
}

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
