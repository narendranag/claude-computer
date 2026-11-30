#!/usr/bin/env bash
# tests/agents-testing.sh — the delegation agents carry the testing standard's rules.
#
# Usage: ./tests/agents-testing.sh
#
# Checks: (1) claude/agents/implementer.md holds the block between the agent-summary markers in
# docs/TESTING.md word for word (blank lines and leading indentation are ignored, since Prettier adds
# both) · (2) the implementer and the mechanic name the report line `Existing tests changed` · (3) the
# mechanic has its stricter rule: never touch a test file the brief doesn't name. When the block in
# docs/TESTING.md changes, this fails until implementer.md matches it.
#
# Exit codes: 0 in step · 1 out of step
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
fail=0

# The text between the markers, without the marker lines, blank lines or leading spaces.
between() { sed -n '/<!-- agent-summary:start -->/,/<!-- agent-summary:end -->/p' "$1" | sed '1d;$d' | sed 's/^[[:space:]]*//' | sed '/^$/d'; }

docs_block="$(between docs/TESTING.md)"
if [ -z "$docs_block" ]; then
  echo "    FAIL docs/TESTING.md has no agent-summary block" >&2
  exit 1
fi
impl_block="$(between claude/agents/implementer.md)"
if [ -z "$impl_block" ]; then
  echo "    FAIL claude/agents/implementer.md has no agent-summary block: copy the one from docs/TESTING.md between the same markers" >&2
  fail=1
elif [ "$impl_block" = "$docs_block" ]; then
  echo "    ok   implementer carries the agent-summary block from docs/TESTING.md word for word"
else
  echo "    FAIL claude/agents/implementer.md differs from the agent-summary block in docs/TESTING.md: fix claude/agents/implementer.md" >&2
  fail=1
fi

for f in implementer mechanic; do
  if grep -q 'Existing tests changed: file:line, why' "claude/agents/$f.md"; then
    echo "    ok   $f names the report line"
  else
    echo "    FAIL claude/agents/$f.md lacks the 'Existing tests changed: file:line, why' report line" >&2
    fail=1
  fi
done

if grep -q "Never touch a test file the brief doesn't name" claude/agents/mechanic.md; then
  echo "    ok   mechanic has its stricter rule"
else
  echo "    FAIL claude/agents/mechanic.md lacks \"Never touch a test file the brief doesn't name\"" >&2
  fail=1
fi

[ "$fail" = 0 ] && echo "agents-testing: ok"
exit "$fail"
