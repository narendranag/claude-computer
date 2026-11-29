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
# claude-global, outside the changelog · (7) the agents: front matter, a model alias, a DECISION NEEDED
# block, the scout read-only, and RULES.md names each · (8) the compact-restore hook: wired on
# SessionStart with the matcher `compact`, silent without a TASKS.md, capped at 60 lines and 4,000 bytes ·
# (9) the cli-tool skill: front matter that names it, and the two commands RULES.md points to exist ·
# (10) the packs: each has a readable PACK.toml, a plugin named operator-<pack> at the version PACK.toml
# gives, listed in the marketplace at ./packs/<pack>/plugin, with skills or commands that have front matter;
# the marketplace lists nothing else; the first plugin is still the core's; a notify channel is one of the pack's tools; a pack's hooks are files under its plugin
#
# Exit codes: 0 every check passed · 1 a check failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
. tests/home.sh
command -v jq > /dev/null || { echo "jq is required" >&2; exit 1; }
command -v python3 > /dev/null || { echo "python3 is required" >&2; exit 1; }

ROOT_DIR="$PWD"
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
npacks="$(find packs -maxdepth 2 -name PACK.toml 2> /dev/null | wc -l | tr -d ' ')"
is "marketplace lists the core plugin and one per pack" "$(jq -r '.plugins | length' .claude-plugin/marketplace.json)" "$((npacks + 1))"
is "marketplace plugin name = plugin.json name" "$(jq -r '.plugins[0].name' .claude-plugin/marketplace.json)" "$plugin_n"
is "marketplace plugin source" "$(jq -r '.plugins[0].source' .claude-plugin/marketplace.json)" "./claude"
for d in agents commands hooks skills; do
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

banner "(6) no claude-global left"
left="$(git grep -l 'claude-global' -- . ':(exclude)CHANGELOG.md' ':(exclude)tests/plugin-layout.sh' 2> /dev/null || true)"
if [ -z "$left" ]; then ok "no tracked file names claude-global"; else bad "claude-global still named in: $(printf '%s' "$left" | paste -sd ' ' -)"; fi

banner "(7) the agents"
# Claude Code finds claude/agents/ by itself, so plugin.json lists none.
is "plugin.json lists no agents" "$(jq 'has("agents")' claude/.claude-plugin/plugin.json)" "false"
for a in implementer mechanic scout; do
  f="claude/agents/$a.md"
  if [ ! -f "$f" ]; then bad "$f is missing"; continue; fi
  fm="$(awk 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit } NR > 1 { print }' "$f")"
  if [ -n "$fm" ]; then ok "$a has front matter"; else bad "$a has no front matter"; continue; fi
  is "$a: name" "$(printf '%s\n' "$fm" | sed -n 's/^name: //p')" "$a"
  if printf '%s\n' "$fm" | grep -q '^description: .'; then ok "$a has a description"; else bad "$a has no description"; fi
  model="$(printf '%s\n' "$fm" | sed -n 's/^model: //p')"
  case "$model" in
    sonnet | haiku | opus | inherit) ok "$a: model $model is an alias" ;;
    *) bad "$a: model '$model' is not an alias (sonnet, haiku, opus or inherit)" ;;
  esac
  for field in 'DECISION NEEDED' 'Question:' 'Context:' 'Options:' 'Recommendation:' 'Done so far:'; do
    if grep -qF "$field" "$f"; then ok "$a has $field"; else bad "$a lacks $field"; fi
  done
  if grep -qi 'undo' "$f"; then ok "$a's report says how to undo"; else bad "$a's report does not say how to undo"; fi
  if grep -qF "\`$a\`" claude/RULES.md; then ok "RULES.md names $a"; else bad "RULES.md does not name $a"; fi
done
is "implementer's model" "$(sed -n 's/^model: //p' claude/agents/implementer.md)" "sonnet"
is "mechanic's model" "$(sed -n 's/^model: //p' claude/agents/mechanic.md)" "haiku"
is "scout's model" "$(sed -n 's/^model: //p' claude/agents/scout.md)" "haiku"
tools="$(sed -n 's/^tools: //p' claude/agents/scout.md)"
if [ -n "$tools" ]; then ok "scout lists its tools: $tools"; else bad "scout lists no tools, so it has them all"; fi
case ",$(printf '%s' "$tools" | tr -d ' ')," in
  *,Edit,* | *,Write,* | *,NotebookEdit,*) bad "scout has a tool that edits: $tools" ;;
  *) ok "scout has no tool that edits" ;;
esac

banner "(8) the compact-restore hook"
is "wired on SessionStart with the matcher compact" \
  "$(jq -r '.hooks.SessionStart[] | select(any(.hooks[]; .command | endswith("/hooks/compact-restore.sh"))) | .matcher' claude/hooks/hooks.json)" \
  "compact"
cr="$PWD/claude/hooks/compact-restore.sh"
crwork="$(mktemp -d "${TMPDIR:-/tmp}/cc-compact-test.XXXXXX")"
trap 'rm -rf "$crwork" "$CC_HOME"' EXIT
mkdir -p "$crwork/empty" "$crwork/brain"
git -C "$crwork/brain" init -q
out="$(printf '{"cwd":"%s"}' "$crwork/empty" | "$cr"; echo "rc=$?")"
is "no TASKS.md: silent, exit 0" "$out" "rc=0"
printf '## Now\n\n- [ ] **Resume here:** edit lib/x.py, then run the tests\n- [ ] write the notes\n\n## Next\n\n- [ ] not shown\n' > "$crwork/brain/TASKS.md"
out="$(printf '{"cwd":"%s"}' "$crwork/brain" | "$cr")"
case "$out" in *"Resume here: edit lib/x.py, then run the tests"*) ok "prints the Resume line" ;; *) bad "no Resume line in: $out" ;; esac
case "$out" in *"- [ ] write the notes"*) ok "prints ## Now" ;; *) bad "no Now in: $out" ;; esac
case "$out" in *"not shown"*) bad "prints something outside ## Now" ;; *) ok "leaves the other sections out" ;; esac
out="$(printf 'not json' | (cd "$crwork/brain" && "$cr"); echo "rc=$?")"
case "$out" in *"rc=0") ok "bad input: exit 0, falls back to the current folder" ;; *) bad "bad input: $out" ;; esac
{
  printf '## Now\n\n- [ ] **Resume here:** %s\n' "$(printf 'r%.0s' $(seq 1 900))"
  for i in $(seq 1 200); do printf -- '- [ ] task %s %s\n' "$i" "$(printf 'x%.0s' $(seq 1 250))"; done
} > "$crwork/brain/TASKS.md"
printf '{"cwd":"%s"}' "$crwork/brain" | "$cr" > "$crwork/big.txt"
lines="$(wc -l < "$crwork/big.txt" | tr -d ' ')"
bytes="$(wc -c < "$crwork/big.txt" | tr -d ' ')"
if [ "$lines" -le 60 ] && [ "$lines" -gt 5 ]; then ok "a long TASKS.md: $lines lines (cap 60)"; else bad "a long TASKS.md: $lines lines (cap 60)"; fi
if [ "$bytes" -le 4000 ] && [ "$bytes" -gt 500 ]; then ok "a long TASKS.md: $bytes bytes (cap 4,000)"; else bad "a long TASKS.md: $bytes bytes (cap 4,000)"; fi
{
  printf '## Now\n\n'
  for i in $(seq 1 200); do printf -- '- [ ] t%s\n' "$i"; done
} > "$crwork/brain/TASKS.md"
lines="$(printf '{"cwd":"%s"}' "$crwork/brain" | "$cr" | wc -l | tr -d ' ')"
if [ "$lines" -eq 60 ]; then ok "200 short tasks: cut at 60 lines"; else bad "200 short tasks: $lines lines, want 60"; fi

banner "(9) the cli-tool skill"
sk=claude/skills/cli-tool/SKILL.md
is "skill name" "$(sed -n 's/^name: //p' "$sk" | head -1)" "cli-tool"
if sed -n '2,6p' "$sk" | grep -q '^description: .'; then ok "the skill has a description"; else bad "the skill has no description"; fi
for w in 'new-tool' 'claude-computer tools' 'cc.secret' 'not checked' 'tests/<name>.sh' '--json'; do
  if grep -qiF -- "$w" "$sk"; then ok "the skill covers $w"; else bad "the skill does not mention $w"; fi
done
# shellcheck disable=SC2016
if grep -qF '`cli-tool`' claude/RULES.md && grep -qF '`claude-computer tools`' claude/RULES.md && [ -x bin/new-tool ]; then ok "RULES.md points to the skill and the tool list, and new-tool exists"; else bad "RULES.md does not point to cli-tool and claude-computer tools, or bin/new-tool is missing"; fi

banner "(10) the packs"
for pj in packs/*/PACK.toml; do
  [ -f "$pj" ] || continue
  d="$(dirname "$pj")"
  pack="$(basename "$d")"
  py="$(python3 - "$ROOT_DIR" "$pj" << 'PY'
import sys
sys.path.insert(0, sys.argv[1] + "/lib")
import contracts
r = contracts.read_pack_manifest(sys.argv[2])
print(f"{r.status}|{r.data['version'] if r.data else ''}|{r.reason}")
PY
)"
  is "$pack: PACK.toml reads" "${py%%|*}" "ok"
  case "$py" in ok\|*) ;; *) printf '         | %s\n' "$py" >&2 ;; esac
  pv="$(printf '%s' "$py" | cut -d'|' -f2)"
  pl="$d/plugin/.claude-plugin/plugin.json"
  if [ -f "$pl" ] && jq -e . "$pl" > /dev/null 2>&1; then
    is "$pack: plugin name" "$(jq -r .name "$pl")" "operator-$pack"
    is "$pack: plugin version = PACK.toml version" "$(jq -r .version "$pl")" "$pv"
  else bad "$pack: $pl is missing or not valid JSON"; fi
  is "$pack: marketplace entry" "$(jq -r --arg n "operator-$pack" '[.plugins[] | select(.name == $n) | .source] | join(",")' .claude-plugin/marketplace.json)" "./packs/$pack/plugin"
  if [ -d "$d/plugin/skills" ] || [ -d "$d/plugin/commands" ]; then ok "$pack: the plugin has skills or commands"; else bad "$pack: the plugin has no skills/ or commands/"; fi
  for sk in "$d"/plugin/skills/*/SKILL.md; do
    [ -f "$sk" ] || continue
    is "$pack: $(basename "$(dirname "$sk")") skill name" "$(sed -n 's/^name: //p' "$sk" | head -1)" "$(basename "$(dirname "$sk")")"
    if sed -n '2,8p' "$sk" | grep -q '^description: .'; then ok "$pack: $(basename "$(dirname "$sk")") has a description"; else bad "$pack: $sk has no description"; fi
  done
  for cm in "$d"/plugin/commands/*.md; do
    [ -f "$cm" ] || continue
    if sed -n '2,6p' "$cm" | grep -q '^description: .'; then ok "$pack: $(basename "$cm") has a description"; else bad "$pack: $cm has no description"; fi
  done
  hj="$d/plugin/hooks/hooks.json"
  if [ -f "$hj" ]; then
    if jq -e . "$hj" > /dev/null 2>&1; then ok "$pack: hooks.json is JSON"; else bad "$pack: $hj is not valid JSON"; fi
    hc="$(jq -r '.hooks[][].hooks[].command' "$hj" 2> /dev/null)"
    if [ -n "$hc" ]; then ok "$pack: hooks.json wires hooks"; else bad "$pack: hooks.json wires nothing"; fi
    while IFS= read -r c; do
      [ -n "$c" ] || continue
      # shellcheck disable=SC2016
      rel="$(printf '%s' "$c" | sed -n 's|^"\${CLAUDE_PLUGIN_ROOT}"/||p')"
      if [ -n "$rel" ] && [ -x "$d/plugin/$rel" ]; then ok "$pack: plugin/$rel is executable"; else bad "$pack: hook $c is not an executable under \${CLAUDE_PLUGIN_ROOT}"; fi
    done <<HOOKS
$hc
HOOKS
  fi
  chan="$(python3 -c 'import sys, tomllib; print(tomllib.load(open(sys.argv[1], "rb")).get("notify", {}).get("channel", ""))' "$pj")"
  if [ -n "$chan" ]; then
    if [ -x "$d/$chan" ]; then ok "$pack: notify channel $chan is an executable of the pack"; else bad "$pack: notify channel $chan is not an executable in the pack"; fi
  fi
  if [ -d "$d/bin" ]; then
    unx="$(find "$d/bin" -maxdepth 1 -type f ! -perm -u+x ! -name '.*' | paste -sd' ' -)"
    is "$pack: every file in bin/ is executable" "$unx" ""
  fi
done
# a pack's [ci] keep globs must be covered by CI_KEEP in the workflow, or its tests would not run when only they changed
ci_keep="$(sed -n 's/^ *CI_KEEP: "\(.*\)"$/\1/p' .github/workflows/ci.yml | head -1)"
for pj in packs/*/PACK.toml; do
  [ -f "$pj" ] || continue
  pack="$(basename "$(dirname "$pj")")"
  globs="$(python3 - "$pj" << 'PY'
import sys, tomllib
print("\n".join(tomllib.load(open(sys.argv[1], "rb")).get("ci", {}).get("keep", [])))
PY
)"
  uncovered=""
  while IFS= read -r g; do
    [ -n "$g" ] || continue
    hit=0
    set -f
    for pat in $ci_keep; do
      # shellcheck disable=SC2254 # a glob on purpose
      case "$g" in $pat) hit=1; break ;; esac
    done
    set +f
    [ "$hit" = 1 ] || uncovered="$uncovered $g"
  done <<GLOBS
$globs
GLOBS
  is "$pack: every [ci] keep glob is in CI_KEEP" "$uncovered" ""
done
extra="$(jq -r '.plugins[1:][] | .name' .claude-plugin/marketplace.json | while IFS= read -r n; do [ -f "packs/${n#operator-}/PACK.toml" ] || printf '%s ' "$n"; done)"
is "every marketplace entry after the core's belongs to a pack" "$extra" ""
if command -v claude > /dev/null 2>&1 && claude plugin validate --help > /dev/null 2>&1; then
  for pl in claude packs/*/plugin; do
    if CLAUDE_CONFIG_DIR="$CC_HOME/claude-config" claude plugin validate "$pl" > /dev/null 2>&1; then ok "claude plugin validate $pl"; else bad "claude plugin validate $pl failed"; fi
  done
else
  ok "claude plugin validate: not run (no claude here)"
fi

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
