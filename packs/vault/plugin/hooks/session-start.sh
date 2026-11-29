#!/usr/bin/env bash
# SessionStart hook of the vault plugin: bring the vault up to date before the session reads it — export
# MacParakeet transcripts that finished since the last sync, then refresh the task copies in ~/vault.
# Only the vault pack has this hook, so it runs only while the pack is on. Quiet when there is no vault.
# Stdout becomes session context, so it is a line or two. Never fails the session.
[ -d "$HOME/vault" ] || exit 0
# timeout is GNU coreutils; fall back to gtimeout, or run unguarded.
to() { local s="$1"; shift; if command -v timeout > /dev/null; then timeout "$s" "$@"; elif command -v gtimeout > /dev/null; then gtimeout "$s" "$@"; else "$@"; fi; }
# The pack's tools are linked on the PATH when it is on; CC_PRODUCT (the settings set it) is the way to the release's own copy.
tool() {
  command -v "$1" 2> /dev/null && return 0
  [ -n "${CC_PRODUCT:-}" ] && [ -x "$CC_PRODUCT/packs/vault/bin/$1" ] && echo "$CC_PRODUCT/packs/vault/bin/$1"
}
if [ -f "$HOME/Library/Application Support/MacParakeet/macparakeet.db" ] && ts="$(tool transcripts-sync)"; then
  to 30 "$ts" 2>&1 | head -1
fi
if t="$(tool tasks-sync)"; then
  to 30 "$t" 2>&1 | head -1
fi
exit 0
