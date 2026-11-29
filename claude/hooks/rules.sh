#!/usr/bin/env bash
# SessionStart hook (startup, resume, compact): hand Claude the product's working rules, RULES.md,
# as additionalContext. Claude Code caps a hook's context at 10,000 characters; tests/plugin-layout.sh
# keeps RULES.md under 9,500. Never fails the session.
RULES="${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}/RULES.md"
[ -f "$RULES" ] || exit 0
command -v jq >/dev/null || { echo "claude-computer: jq is missing, so the working rules were not loaded (brew install jq)"; exit 0; }
jq -Rs '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: .}}' "$RULES"
exit 0
