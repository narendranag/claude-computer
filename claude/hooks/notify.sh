#!/usr/bin/env bash
# Notification hook: Claude is waiting for you (permission prompt or idle input) → Telegram.
CC_PRODUCT="${CC_PRODUCT:-$(cd -P "$(dirname "$0")/../.." 2>/dev/null && pwd)}"
input="$(cat)"
msg="$(printf '%s' "$input" | jq -r '.message // "waiting for input"' 2>/dev/null)"
cwd="$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)"
"$CC_PRODUCT/bin/tg-send" "⏳ $msg — ${cwd/#$HOME/~}" >/dev/null 2>&1 || true
exit 0
