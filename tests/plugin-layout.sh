#!/usr/bin/env bash
# tests/plugin-layout.sh — claude/ is a Claude Code plugin and the repo root is its marketplace.
#
# Usage: ./tests/plugin-layout.sh
#
# Checks: (1) the plugin's version is the product's: plugin.json, .template-version and install.sh's
# VERSION agree · (2) the manifests parse and the marketplace lists the plugin at ./claude · (3) every
# hook in hooks.json is a file under ${CLAUDE_PLUGIN_ROOT}, executable, and no hook is wired in the
# settings base · (4) RULES.md stays under 9,500 characters (Claude Code cuts a hook's context at
# 10,000), has no placeholders, and the SessionStart hook returns exactly it as additionalContext ·
# (5) the working-rules skill points at RULES.md instead of copying it · (6) nothing tracked still names
# claude-global, outside the changelog
#
# Exit codes: 0 every check passed · 1 a check failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
. tests/home.sh
command -v jq > /dev/null || { echo "jq is required" >&2; exit 1; }
command -v python3 > /dev/null || { echo "python3 is required" >&2; exit 1; }

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
is() { # is <description> <got> <want>
  if [ "$2" = "$3" ]; then ok "$1: $3"; else bad "$1: want '$3', got '$2'"; fi
}
banner() { printf '\n%s\n' "== $1"; }

RULES_CAP=9500

banner "(1) one version"
plugin_v="$(jq -r .version claude/.claude-plugin/plugin.json)"
tmpl_v="$(sed 's/^v//' .template-version | tr -d '[:space:]')"
install_v="$(sed -n 's/^VERSION="\(.*\)"$/\1/p' install.sh | head -1)"
is "plugin.json version = .template-version" "$plugin_v" "$tmpl_v"
is "plugin.json version = install.sh VERSION" "$plugin_v" "$install_v"

banner "(2) the manifests"
for f in claude/.claude-plugin/plugin.json .claude-plugin/marketplace.json claude/hooks/hooks.json settings/base.json; do
  if jq -e . "$f" > /dev/null 2>&1; then ok "$f is JSON"; else bad "$f is not valid JSON"; fi
done
# The plugin's name is whatever plugin.json says; everything else must agree with it.
plugin_n="$(jq -r .name claude/.claude-plugin/plugin.json)"
is "marketplace lists one plugin" "$(jq -r '.plugins | length' .claude-plugin/marketplace.json)" "1"
is "marketplace plugin name = plugin.json name" "$(jq -r '.plugins[0].name' .claude-plugin/marketplace.json)" "$plugin_n"
is "marketplace plugin source" "$(jq -r '.plugins[0].source' .claude-plugin/marketplace.json)" "./claude"
for d in commands agents hooks skills; do
  if [ -d "claude/$d" ]; then ok "claude/$d exists"; else bad "claude/$d is missing"; fi
done

banner "(3) hooks"
is "the settings base wires no hooks" "$(jq 'has("hooks")' settings/base.json)" "false"
cmds="$(jq -r '.hooks[][].hooks[].command' claude/hooks/hooks.json)"
if [ -n "$cmds" ]; then ok "hooks.json wires hooks"; else bad "hooks.json wires nothing"; fi
while IFS= read -r c; do
  [ -n "$c" ] || continue
  # shellcheck disable=SC2016
  rel="$(printf '%s' "$c" | sed -n 's|^"\${CLAUDE_PLUGIN_ROOT}"/||p')"
  if [ -z "$rel" ]; then bad "not under \${CLAUDE_PLUGIN_ROOT}: $c"; continue; fi
  if [ -x "claude/$rel" ]; then ok "claude/$rel is executable"; else bad "claude/$rel is missing or not executable"; fi
done <<HOOKS
$cmds
HOOKS
is "events wired" "$(jq -r '.hooks | keys | join(",")' claude/hooks/hooks.json)" "Notification,SessionStart,Stop,UserPromptSubmit"
is "the rules hook's matcher" \
  "$(jq -r '.hooks.SessionStart[] | select(any(.hooks[]; .command | endswith("/hooks/rules.sh"))) | .matcher' claude/hooks/hooks.json)" \
  "startup|resume|compact"

banner "(4) RULES.md"
chars="$(python3 -c 'import sys; print(len(open(sys.argv[1], encoding="utf-8").read()))' claude/RULES.md)"
if [ "$chars" -le "$RULES_CAP" ]; then
  ok "RULES.md is $chars characters (cap $RULES_CAP)"
else
  bad "RULES.md is $chars characters, over the $RULES_CAP cap (Claude Code cuts a hook's context at 10,000)"
fi
if grep -q '{{' claude/RULES.md; then bad "RULES.md has a {{placeholder}}: nothing fills it in a plugin"; else ok "no placeholders"; fi
out="$(env -u CLAUDE_PLUGIN_ROOT claude/hooks/rules.sh)"
is "hook event name" "$(printf '%s' "$out" | jq -r '.hookSpecificOutput.hookEventName')" "SessionStart"
got="$(printf '%s' "$out" | jq -j '.hookSpecificOutput.additionalContext' | python3 -c 'import sys; print(len(sys.stdin.read()))')"
is "additionalContext is RULES.md ($chars characters)" "$got" "$chars"
out="$(CLAUDE_PLUGIN_ROOT="$PWD/claude" claude/hooks/rules.sh)"
is "hook honours CLAUDE_PLUGIN_ROOT" "$(printf '%s' "$out" | jq -r '.hookSpecificOutput.hookEventName')" "SessionStart"

banner "(5) the working-rules skill"
sk=claude/skills/working-rules/SKILL.md
is "skill name" "$(sed -n 's/^name: //p' "$sk" | head -1)" "working-rules"
# shellcheck disable=SC2016
if grep -qF '${CLAUDE_PLUGIN_ROOT}/RULES.md' "$sk"; then ok "the skill points at RULES.md"; else bad "the skill does not point at \${CLAUDE_PLUGIN_ROOT}/RULES.md"; fi
if [ "$(wc -c < "$sk")" -lt 1500 ]; then ok "the skill is a pointer, not a copy"; else bad "the skill is over 1,500 bytes: is the text copied?"; fi

if [ -f claude/skills/voice-transcripts/SKILL.md ]; then ok "the voice-transcripts skill exists"; else bad "claude/skills/voice-transcripts/SKILL.md is missing"; fi

banner "(6) no claude-global left"
left="$(git grep -l 'claude-global' -- . ':(exclude)CHANGELOG.md' ':(exclude)tests/plugin-layout.sh' 2> /dev/null || true)"
if [ -z "$left" ]; then ok "no tracked file names claude-global"; else bad "claude-global still named in: $(printf '%s' "$left" | paste -sd ' ' -)"; fi

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
