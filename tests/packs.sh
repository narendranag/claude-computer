#!/usr/bin/env bash
# tests/packs.sh — `claude-computer pack list|add|remove|doctor` against a throwaway source repo, data
# folder, instance, HOME and Claude settings. Stubs stand in for claude, brew, launchctl, plutil, uname and
# sops, so nothing is installed, loaded or decrypted, and the sops stub fails any case that reaches for it.
#
# Usage: ./tests/packs.sh
#
# The "product" is a small synthetic one in a local repo: the real bin/claude-computer, settings-build and
# schedule and notify, the libs they need, the real packs (google, research, storage, telegram, vault), and three toy packs: notes (needs research, a
# Homebrew package, a secret, an account and a job), loopa and loopb (each needs the other). Release
# v1.0.0-p1 has them all; v1.0.0-p2 has no notes.
#
# Cases: (1) list, text and JSON · (2) add research, the brew prompt answered no: wrappers by name, the plugin
# enabled in the built settings and installed, packs.toml edited with its comments kept, the secrets named
# and never read, the account "not checked", an undo line · (3) add again: nothing moves · (4) remove ·
# (5) add notes: the pack it needs comes with it, brew --yes, the job installed through schedule · (6) remove
# refused while another pack needs it · (7) doctor: ok, problem and not checked, one pack or all, and the
# core doctor · (8) remove notes: job, wrapper, plugin and packs.toml follow, research then goes too · (9) a
# circle of packs, an unknown pack, usage errors · (10) update to a release without notes warns first, doctor
# names the pack, the wrappers follow; rollback puts them back
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
# SC2015: `ok` and `bad` never fail, so A && ok || bad is if-then-else here.
# SC2016: the stubs are written single-quoted on purpose; they expand when they run.
# shellcheck disable=SC2015,SC2016
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
for t in uv jq git tar python3; do command -v "$t" > /dev/null || { echo "$t is required" >&2; exit 1; }; done

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-packs-test.XXXXXX")" && pwd -P)"
. tests/home.sh
HOME_TMP="$CC_HOME"
trap 'chmod -R u+w "$WORK" 2> /dev/null; rm -rf "$WORK" "$HOME_TMP"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
check_exit() { if [ "$1" = "$2" ]; then ok "exit $2"; else bad "exit: want $1, got $2 ($(tail -n 4 "$WORK/err" "$WORK/out" 2> /dev/null | tr '\n' '|'))"; fi; }
says()  { if grep -qF -- "$1" "$WORK/out" "$WORK/err"; then ok "says: $1"; else bad "no '$1' in: $(head -c 600 "$WORK/out" "$WORK/err" | tr '\n' '|')"; fi; }
silent() { if grep -qF -- "$1" "$WORK/out" "$WORK/err"; then bad "says '$1'"; else ok "silent on: $1"; fi; }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
banner() { printf '\n%s\n' "== $1"; }

export HOME="$WORK/home" CC_DATA="$WORK/data" CC_HOME="$WORK/inst" CLAUDE_CONFIG_DIR="$WORK/cfg" CC_STATE="$WORK/state"
export XDG_DATA_HOME="$WORK/xdg"
unset CC_SECRETS_FILE
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_NOSYSTEM=1 NO_COLOR=1
mkdir -p "$HOME" "$CLAUDE_CONFIG_DIR" "$CC_STATE"
git config --global init.defaultBranch main
git config --global advice.detachedHead false
DATA="$CC_DATA"
SRC="$WORK/src"

# ------------------------------------------------------------------ stubs
STUB="$WORK/stub"
mkdir -p "$STUB"
export STUB_STATE="$WORK/stub-state" STUB_LOG="$WORK/stub.log"
mkdir -p "$STUB_STATE"
: > "$STUB_LOG"
cat > "$STUB/claude" <<'EOF'
#!/bin/sh
# claude plugin …, with every plugin in $STUB_STATE/plugins ("<id> <version>")
echo "$*" >> "$STUB_LOG"
[ "$1" = plugin ] || exit 2
sub="$2"; shift 2
S="$STUB_STATE"
case "$sub" in
  marketplace)
    case "$1" in
      list) if [ -f "$S/mkt" ]; then printf '[{"name":"operator","path":"%s"}]\n' "$(cat "$S/mkt")"; else echo '[]'; fi ;;
      add) printf '%s\n' "$2" > "$S/mkt" ;;
      update) [ -f "$S/mkt" ] || exit 1 ;;
    esac ;;
  install | update)
    id="$1"; name="${id%@*}"
    [ -f "$S/mkt" ] || exit 1
    if [ "$sub" = update ] && ! grep -q "^$id " "$S/plugins" 2> /dev/null; then exit 1; fi
    src="$(jq -r --arg n "$name" '.plugins[] | select(.name == $n) | .source' "$(cat "$S/mkt")/.claude-plugin/marketplace.json")"
    v="$(jq -r .version "$(cat "$S/mkt")/$src/.claude-plugin/plugin.json")"
    { grep -v "^$id " "$S/plugins" 2> /dev/null; echo "$id $v"; } > "$S/plugins.new"; mv "$S/plugins.new" "$S/plugins" ;;
  uninstall)
    id="$1"
    grep -q "^$id " "$S/plugins" 2> /dev/null || { echo "$id is not installed" >&2; exit 1; }
    grep -v "^$id " "$S/plugins" > "$S/plugins.new"; mv "$S/plugins.new" "$S/plugins" ;;
  list)
    if [ -s "$S/plugins" ]; then jq -R -s -c '[split("\n")[] | select(length > 0) | split(" ") | {id: .[0], version: .[1], scope: "user"}]' "$S/plugins"; else echo '[]'; fi ;;
esac
EOF
cat > "$STUB/brew" <<'EOF'
#!/bin/sh
echo "$*" >> "$STUB_LOG.brew"
d="$STUB_STATE/brew"; mkdir -p "$d"
case "$1" in
  list) [ "$2" = --versions ] && [ -f "$d/$3" ] && { echo "$3 1.0"; exit 0; }; exit 1 ;;
  install) shift; for p in "$@"; do : > "$d/${p##*/}"; done ;;
esac
EOF
cat > "$STUB/launchctl" <<'EOF'
#!/bin/sh
echo "$*" >> "$STUB_LOG.launchctl"
d="$STUB_STATE/launchd"; mkdir -p "$d"
case "$1" in
  print) [ -f "$d/${2##*/}" ] ;;
  bootstrap) : > "$d/$(basename "$3" .plist)" ;;
  bootout) rm -f "$d/${2##*/}" ;;
esac
EOF
printf '#!/bin/sh\nexit 0\n' > "$STUB/plutil"
printf '#!/bin/sh\necho "sops was called: $*" >> "$STUB_LOG.sops"\nexit 1\n' > "$STUB/sops"
printf '#!/bin/sh\n[ "$1" = "-s" ] && { echo Darwin; exit 0; }\nexec %s "$@"\n' "$(command -v uname)" > "$STUB/uname"
chmod +x "$STUB"/*
BASEPATH="$PATH"
INSTBIN="$CC_HOME/bin"
export PATH="$INSTBIN:$DATA/bin:$STUB:$BASEPATH"

# ------------------------------------------------------------------ a source repo
mkdir -p "$SRC/bin" "$SRC/lib" "$SRC/settings" "$SRC/.claude-plugin" "$SRC/claude/.claude-plugin" "$SRC/templates/instance" "$SRC/packs"
cp -p "$ROOT/bin/claude-computer" "$ROOT/bin/settings-build" "$ROOT/bin/schedule" "$ROOT/bin/notify" "$SRC/bin/"
cp -p "$ROOT/lib/cc.py" "$ROOT/lib/cc_setup.py" "$ROOT/lib/cc_packs.py" "$ROOT/lib/contracts.py" "$ROOT/lib/common.sh" "$SRC/lib/"
cp "$ROOT/settings/base.json" "$SRC/settings/"
cp "$ROOT/claude/.claude-plugin/plugin.json" "$SRC/claude/.claude-plugin/"
cp "$ROOT/templates/instance/packs.toml" "$SRC/templates/instance/"
for p in google research storage telegram vault; do cp -R "$ROOT/packs/$p" "$SRC/packs/$p"; done
# the channel's tool is a stand-in that logs what notify gave it and fails when asked to; nothing reaches Telegram
cat > "$SRC/packs/telegram/bin/tg-send" <<'EOF2'
#!/bin/sh
echo "tg-send: $*" >> "$STUB_LOG.tg"
[ -z "${STUB_TG_FAIL:-}" ] || { echo "telegram: chat not found" >&2; exit 1; }
EOF2
cat > "$SRC/bin/hello" <<'EOF'
#!/bin/sh
echo hello
EOF
chmod +x "$SRC/bin/hello"
printf 'https://example.invalid/claude-computer.git\n' > "$SRC/UPSTREAM"

mkpack() { # mkpack <name> <PACK.toml body after the header> [tool]
  mkdir -p "$SRC/packs/$1/plugin/.claude-plugin"
  printf 'name = "%s"\nsummary = "A toy pack called %s."\nversion = "0.2.0"\n%s\n' "$1" "$1" "$2" > "$SRC/packs/$1/PACK.toml"
  printf '{"name":"operator-%s","version":"0.2.0","description":"toy"}\n' "$1" > "$SRC/packs/$1/plugin/.claude-plugin/plugin.json"
  if [ -n "${3:-}" ]; then mkdir -p "$SRC/packs/$1/bin"; printf '#!/bin/sh\necho %s\n' "$3" > "$SRC/packs/$1/bin/$3"; chmod +x "$SRC/packs/$1/bin/$3"; fi
}
mkpack notes '[needs]
packs = ["research"]
brew = ["fakepkg"]
secrets = ["notes.token"]
accounts = ["A notes account"]

[[job]]
name = "notes-tick"
schedule = "interval:600"
command = "notes-tool tick"
' notes-tool
mkpack loopa '[needs]
packs = ["loopb"]
'
mkpack loopb '[needs]
packs = ["loopa"]
'
jq '.plugins += [{"name":"operator-notes","source":"./packs/notes/plugin"},{"name":"operator-loopa","source":"./packs/loopa/plugin"},{"name":"operator-loopb","source":"./packs/loopb/plugin"}]
' "$ROOT/.claude-plugin/marketplace.json" > "$SRC/.claude-plugin/marketplace.json"
git -C "$SRC" init -q

release() { # release <tag>: the plugin version and .template-version are the tag, then commit and tag
  jq --arg v "${1#v}" '.version = $v' "$SRC/claude/.claude-plugin/plugin.json" > "$WORK/pj" && cp "$WORK/pj" "$SRC/claude/.claude-plugin/plugin.json"
  printf '%s\n' "$1" > "$SRC/.template-version"
  git -C "$SRC" add -A && git -C "$SRC" commit -q -m "release $1" && git -C "$SRC" tag "$1"
}
printf '# Changelog\n\n## [Unreleased]\n\n## [1.0.0-p1] — 2026-01-01\n\n- the first release\n' > "$SRC/CHANGELOG.md"
release v1.0.0-p1
git -C "$SRC" rm -q -r packs/notes
jq '.plugins |= map(select(.name != "operator-notes"))' "$SRC/.claude-plugin/marketplace.json" > "$WORK/mj" && cp "$WORK/mj" "$SRC/.claude-plugin/marketplace.json"
printf '# Changelog\n\n## [Unreleased]\n\n## [1.0.0-p2] — 2026-01-02\n\n- the second release: no notes pack\n\n## [1.0.0-p1] — 2026-01-01\n\n- the first release\n' > "$SRC/CHANGELOG.md"
release v1.0.0-p2

# The instance: a folder with the template's packs.toml, comments and all.
mkdir -p "$CC_HOME"
cp "$ROOT/templates/instance/packs.toml" "$CC_HOME/packs.toml"
COMMENTS="$(grep -c '^#' "$CC_HOME/packs.toml")"

run() { "$@" > "$WORK/out" 2> "$WORK/err" < /dev/null; RC=$?; return "$RC"; }
cc() { run "$DATA/bin/claude-computer" "$@"; }
settings() { jq -r "$1" "$CLAUDE_CONFIG_DIR/settings.json"; }
enabled() { python3 -c 'import sys, tomllib; print(",".join(tomllib.load(open(sys.argv[1], "rb"))["enabled"]))' "$CC_HOME/packs.toml"; }
logged() { grep -cF -- "$1" "$STUB_LOG" 2> /dev/null; }
plugins_in_claude() { cut -d' ' -f1 "$STUB_STATE/plugins" 2> /dev/null | sort | paste -sd, -; }
check_row() { jq -r --arg id "$1" '[.checks[] | select(.id == $id) | .status] | join(",")' "$WORK/out"; }
# pty_run <answer> <cmd…>: the command with a terminal on stdin, which types <answer> and Enter
pty_run() {
  python3 - "$@" > "$WORK/out" 2> "$WORK/err" << 'PY'
import os, pty, subprocess, sys
answer, cmd = sys.argv[1], sys.argv[2:]
m, s = pty.openpty()
p = subprocess.Popen(cmd, stdin=s, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, close_fds=True)
os.close(s)
os.write(m, (answer + "\n").encode())
sys.stdout.buffer.write(p.communicate()[0])
sys.exit(p.returncode)
PY
  RC=$?
  return "$RC"
}

run "$ROOT/bin/claude-computer" install --source "$SRC" --to v1.0.0-p1
[ "$RC" = 0 ] && ok "installed v1.0.0-p1" || { bad "install failed: $(cat "$WORK/err")"; exit 1; }
is "$(plugins_in_claude)" "operator@operator" "only the core plugin to begin with"

# ------------------------------------------------------------------
banner "(1) list"
cc pack list; check_exit 0 $?
says "research"
says "notes"
says "A toy pack called notes."
says "off"
silent " on "
cc pack list --json; check_exit 0 $?
is "$(jq -r '[.packs[] | select(.enabled)] | length' "$WORK/out")" 0 "json: none on"
is "$(jq -r '[.packs[].name] | join(",")' "$WORK/out")" "google,loopa,loopb,notes,research,storage,telegram,vault" "json: the packs of the release"
is "$(jq -r '.release' "$WORK/out")" "v1.0.0-p1" "json: the release"
cc pack list research; check_exit 2 $?

# ------------------------------------------------------------------
banner "(2) add research, the brew prompt answered no"
pty_run n "$DATA/bin/claude-computer" pack add research; check_exit 0 $?
says "Install with Homebrew: jq? [y/N]"
says "not installed: jq"
says "brew install jq"
says "secrets set tavily.api_key"
says "secrets set exa.api_key"
says "secrets set firecrawl.api_key"
says "not checked: you need A Tavily, an Exa and a Firecrawl account"
says "To undo: claude-computer pack remove research"
[ ! -e "$STUB_LOG.sops" ] && ok "the store was never decrypted" || bad "sops was called: $(cat "$STUB_LOG.sops")"
silent "ENC["

# ------------------------------------------------------------------
is "$(cat "$STUB_LOG.brew" 2> /dev/null | grep -c '^install')" 0 "brew install was not run"
is "$(enabled)" "research" "packs.toml: research is on"
is "$(grep -c '^#' "$CC_HOME/packs.toml")" "$COMMENTS" "packs.toml keeps its comments"
grep -q '^enabled = \["research"\]$' "$CC_HOME/packs.toml" && ok "one tidy enabled line" || bad "packs.toml: $(grep enabled "$CC_HOME/packs.toml")"
for t in tavily exa firecrawl browse; do [ -x "$DATA/bin/$t" ] && ok "wrapper: $t" || bad "no wrapper for $t"; done
grep -qF "$DATA/current/packs/research/bin/tavily" "$DATA/bin/tavily" && ok "the wrapper runs the pack's tool through current" || bad "wrapper: $(cat "$DATA/bin/tavily")"
tavily --help > "$WORK/out" 2> "$WORK/err"; check_exit 0 $?
says "tavily"
is "$(settings '.enabledPlugins["operator-research@operator"]')" "true" "settings: operator-research@operator enabled"
is "$(settings '.enabledPlugins["operator@operator"]')" "true" "settings: the core plugin still is"
[ "$(logged 'plugin install operator-research@operator --scope user')" = 1 ] && ok "claude: plugin install operator-research@operator --scope user" || bad "no plugin install for research"
is "$(plugins_in_claude)" "operator-research@operator,operator@operator" "Claude Code has both plugins"

banner "(3) add again: nothing moves"
before="$(shasum "$CC_HOME/packs.toml" "$CLAUDE_CONFIG_DIR/settings.json" | sort)"
cc pack add research --yes; check_exit 0 $?
says "already on"
after="$(shasum "$CC_HOME/packs.toml" "$CLAUDE_CONFIG_DIR/settings.json" | sort)"
is "$after" "$before" "packs.toml and the settings are byte for byte the same"
cc pack add research --json; check_exit 0 $?
is "$(jq -r '.ok' "$WORK/out")" "true" "json: ok"
is "$(jq -r '.steps[0].status' "$WORK/out")" "skipped" "json: the first step says skipped"

# ------------------------------------------------------------------
banner "(4) remove"
cc pack remove research; check_exit 0 $?
says "To undo: claude-computer pack add research"
is "$(enabled)" "" "packs.toml: nothing on"
[ ! -e "$DATA/bin/tavily" ] && ok "the wrappers are gone" || bad "tavily is still wrapped"
[ -x "$DATA/bin/hello" ] && ok "the core's wrappers stay" || bad "hello lost its wrapper"
is "$(settings '.enabledPlugins["operator-research@operator"]')" "null" "settings: the pack's plugin is no longer enabled"
is "$(plugins_in_claude)" "operator@operator" "Claude Code lost the pack's plugin only"
is "$(grep -c '^#' "$CC_HOME/packs.toml")" "$COMMENTS" "the comments are still there"
cc pack remove research; check_exit 0 $?
says "is not on"

# ------------------------------------------------------------------
banner "(5) add notes: the pack it needs comes with it"
cc pack add notes --yes; check_exit 0 $?
says "notes: not set: notes.token"
says "secrets set notes.token"
says "secrets set tavily.api_key"
is "$(enabled)" "research,notes" "packs.toml: research first, then notes"
is "$(grep -c '^install' "$STUB_LOG.brew")" 1 "one brew install"
grep -q '^install jq fakepkg$' "$STUB_LOG.brew" && ok "brew install jq fakepkg" || bad "brew log: $(cat "$STUB_LOG.brew")"
for t in tavily notes-tool; do [ -x "$DATA/bin/$t" ] && ok "wrapper: $t" || bad "no wrapper for $t"; done
is "$(notes-tool)" "notes-tool" "the pack's tool runs by name"
is "$(plugins_in_claude)" "operator-notes@operator,operator-research@operator,operator@operator" "all three plugins in Claude Code"
is "$(settings '.enabledPlugins["operator-notes@operator"]')" "true" "settings: operator-notes@operator enabled"
PLIST="$HOME/Library/LaunchAgents/local.claude-computer.notes-tick.plist"
[ -f "$PLIST" ] && ok "the job's plist is written" || bad "no plist at $PLIST"
grep -qF "notes-tool tick" "$PLIST" && grep -qF "<integer>600</integer>" "$PLIST" && ok "the plist has the command and the interval" || bad "plist: $(cat "$PLIST")"
grep -qF "$DATA/bin" "$PLIST" && ok "the job's PATH has the wrappers' folder" || bad "no wrappers' folder on the job's PATH"
grep -q '^bootstrap ' "$STUB_LOG.launchctl" && ok "launchctl bootstrap (a stub)" || bad "launchctl log: $(cat "$STUB_LOG.launchctl" 2> /dev/null)"
"$DATA/bin/schedule" list > "$WORK/out" 2> "$WORK/err"; check_exit 0 $?
says "notes-tick"
says "a pack's"
run "$DATA/bin/schedule" define map-check interval:60 true; check_exit 2 $?
run "$DATA/bin/schedule" define bad-when "every day" true; check_exit 2 $?

# ------------------------------------------------------------------
banner "(6) remove refused while another pack needs it"
cc pack remove research; check_exit 1 $?
says "notes needs research"
is "$(enabled)" "research,notes" "nothing changed"
[ -x "$DATA/bin/tavily" ] && ok "the wrappers stayed" || bad "tavily lost its wrapper"

# ------------------------------------------------------------------
banner "(7) doctor"
cc pack doctor --json; check_exit 1 $?
is "$(check_row research)" "ok" "research: in the release"
is "$(check_row research/brew)" "ok" "research/brew: installed (by the --yes above)"
is "$(check_row research/secret)" "problem,problem,problem" "research/secret: three missing"
is "$(check_row research/tools)" "ok" "research/tools: linked"
is "$(check_row research/plugin)" "ok" "research/plugin: enabled and installed"
is "$(check_row research/account)" "not checked" "research/account: not checked, never ok"
is "$(check_row notes/packs)" "ok" "notes/packs: research is on"
is "$(check_row notes/job)" "ok" "notes/job: loaded"
cc pack doctor notes --json
is "$(jq -r '[.checks[].id | select(startswith("research/"))] | length' "$WORK/out")" 0 "doctor NAME shows that pack only"
cc pack doctor; check_exit 1 $?
says "problem"
says "not checked"
cc pack doctor nope; check_exit 2 $?
# the store, with the keys there (the layout sops writes; the values are not real)
mkdir -p "$CC_HOME/secrets"
cat > "$CC_HOME/secrets/secrets.yaml" <<'EOF'
tavily:
    api_key: ENC[AES256_GCM,data:aaaa,type:str]
exa:
    api_key: ENC[AES256_GCM,data:bbbb,type:str]
firecrawl:
    api_key: ENC[AES256_GCM,data:cccc,type:str]
notes:
    token: ENC[AES256_GCM,data:dddd,type:str]
EOF
cc pack doctor --json; check_exit 0 $?
is "$(check_row research/secret)" "ok,ok,ok" "research/secret: set once the store has them"
is "$(jq -r '.ok' "$WORK/out")" "true" "json: ok, with only accounts not checked"
[ ! -e "$STUB_LOG.sops" ] && ok "doctor never decrypted the store" || bad "sops was called"
sed -i.bak 's/token: ENC.*/token:/' "$CC_HOME/secrets/secrets.yaml" && rm "$CC_HOME/secrets/secrets.yaml.bak"
cc pack doctor notes --json; check_exit 1 $?
is "$(check_row notes/secret)" "problem" "an empty value is not set"
# a broken piece shows
mv "$DATA/bin/tavily" "$WORK/tavily.away"
cc pack doctor research --json; check_exit 1 $?
is "$(check_row research/tools)" "problem" "a missing wrapper is a problem"
mv "$WORK/tavily.away" "$DATA/bin/tavily"
rm "$STUB_STATE/launchd/local.claude-computer.notes-tick"
cc pack doctor notes --json
is "$(check_row notes/job)" "problem" "a job that is not loaded is a problem"
cc pack add notes --yes > /dev/null 2>&1 || true
cc pack doctor notes --json
is "$(check_row notes/job)" "ok" "pack add on a pack that is on repairs the job"
# the core doctor
cc doctor --json
is "$(jq -r '[.checks[].id | select(startswith("research"))] | length > 0' "$WORK/out")" "true" "the core doctor reports the packs too"
is "$(check_row notes/job)" "ok" "…with the same rows"

# ------------------------------------------------------------------
banner "(8) remove notes, then research"
cc pack remove notes; check_exit 0 $?
says "removed notes-tick"
[ ! -f "$PLIST" ] && ok "the plist is gone" || bad "the plist is still there"
grep -q '^bootout .*notes-tick' "$STUB_LOG.launchctl" && ok "launchctl bootout (a stub)" || bad "no bootout"
[ ! -e "$DATA/bin/notes-tool" ] && ok "notes-tool lost its wrapper" || bad "notes-tool is still wrapped"
[ -x "$DATA/bin/tavily" ] && ok "research's wrappers stay" || bad "tavily lost its wrapper"
is "$(enabled)" "research" "packs.toml: research only"
is "$(settings '.enabledPlugins["operator-notes@operator"]')" "null" "settings: notes is no longer enabled"
is "$(plugins_in_claude)" "operator-research@operator,operator@operator" "Claude Code lost notes' plugin"
says "Homebrew packages, secrets and the machine record: yours"
grep -q '^install' "$STUB_LOG.brew" && [ "$(grep -c '^uninstall' "$STUB_LOG.brew")" = 0 ] && ok "brew packages are left alone" || bad "brew log: $(cat "$STUB_LOG.brew")"
cc pack remove research; check_exit 0 $?
is "$(enabled)" "" "nothing on"

# ------------------------------------------------------------------
banner "(9) a circle, an unknown pack, usage"
cc pack add loopa; check_exit 1 $?
says "packs need each other in a circle: loopa → loopb → loopa"
is "$(enabled)" "" "nothing was written"
cc pack add nope; check_exit 2 $?
says "no pack called nope"
cc pack add; check_exit 2 $?
cc pack frob; check_exit 2 $?
cc pack; check_exit 2 $?
cc pack list --bogus; check_exit 2 $?
mv "$CC_HOME/packs.toml" "$WORK/packs.toml.away"
cc pack add research --yes; check_exit 0 $?
is "$(enabled)" "research" "no packs.toml: made from the release's template"
is "$(grep -c '^#' "$CC_HOME/packs.toml")" "$COMMENTS" "…with its comments"
printf 'enabled = "research"\n' > "$CC_HOME/packs.toml"
cc pack add notes --yes; check_exit 5 $?
says "enabled must be a list"
cc pack list; check_exit 0 $?
cc doctor --json
is "$(check_row packs)" "problem" "the core doctor names a broken packs.toml"
printf '# kept\nenabled = ["research", "notes"] # both\n' > "$CC_HOME/packs.toml"
cc pack remove notes --yes; check_exit 0 $?
is "$(cat "$CC_HOME/packs.toml")" '# kept
enabled = ["research"] # both' "a hand-written file keeps its comments, even on the line"

# ------------------------------------------------------------------
banner "(10) update to a release without notes"
printf 'enabled = ["research", "notes"]\n' > "$CC_HOME/packs.toml"
cc install > /dev/null 2>&1
cc pack doctor notes --json
is "$(check_row notes)" "ok" "before: notes is in v1.0.0-p1"
cc update --yes; check_exit 0 $?
says "warning: you have notes on, and v1.0.0-p2 has no such pack"
says "pack remove notes"
is "$(basename "$(readlink "$DATA/current")")" "v1.0.0-p2" "the update went ahead all the same"
[ ! -e "$DATA/bin/notes-tool" ] && ok "notes-tool lost its wrapper" || bad "notes-tool is still wrapped"
grep -qF "$DATA/current/packs/research/bin/tavily" "$DATA/bin/tavily" && [ -f "$DATA/releases/v1.0.0-p2/packs/research/bin/tavily" ] && ok "research's wrappers follow current" || bad "tavily: $(cat "$DATA/bin/tavily")"
is "$(settings '.enabledPlugins["operator-notes@operator"]')" "null" "settings: no plugin for a pack the release lacks"
is "$(settings '.enabledPlugins["operator-research@operator"]')" "true" "settings: research's stays"
cc doctor --json; check_exit 1 $?
is "$(check_row notes)" "problem" "doctor: notes is a problem"
says "is on in packs.toml but not in v1.0.0-p2"
cc pack doctor --json
is "$(check_row research/tools)" "ok" "research's tools are linked to the new release"
cc rollback --yes; check_exit 0 $?
[ -x "$DATA/bin/notes-tool" ] && ok "rollback: notes-tool is wrapped again" || bad "no wrapper for notes-tool"
is "$(basename "$(readlink "$DATA/current")")" "v1.0.0-p1" "rollback: current is the first release again"
[ -x "$DATA/current/packs/research/bin/tavily" ] && ok "rollback: research's tool runs from it" || bad "tavily: $(cat "$DATA/bin/tavily")"
is "$(settings '.enabledPlugins["operator-notes@operator"]')" "true" "rollback: the plugin is enabled again"
cc pack doctor notes --json
is "$(check_row notes/tools)" "ok" "rollback: notes' tools are linked"
is "$(check_row notes/plugin)" "ok" "rollback: notes' plugin is at the release's version"

# ------------------------------------------------------------------
banner "(11) the telegram pack is a channel of notify --urgent"
cc pack remove notes --yes > /dev/null 2>&1
cc pack remove research --yes > /dev/null 2>&1
is "$(enabled)" "" "nothing on to begin with"
export CC_NOTIFY_BANNER=off
: > "$STUB_LOG.tg"
run "$DATA/bin/notify" --urgent "nobody is listening"; check_exit 0 $?
is "$(grep -c . "$STUB_LOG.tg")" 0 "no pack on: no channel is called"
is "$(jq -r .text "$CC_STATE/notify.jsonl" | tail -1)" "nobody is listening" "…and the message is in the log"
cc pack add telegram --yes; check_exit 0 $?
says "secrets set telegram.token"
says "secrets set telegram.chat_id"
says "not checked: you need A Telegram account and a bot of your own"
[ -x "$DATA/bin/tg-send" ] && ok "wrapper: tg-send" || bad "no wrapper for tg-send"
is "$(settings '.enabledPlugins["operator-telegram@operator"]')" "true" "settings: operator-telegram@operator enabled"
run "$DATA/bin/notify" "only for the log"; check_exit 0 $?
is "$(grep -c . "$STUB_LOG.tg")" 0 "a message that is not urgent never reaches the channel"
run "$DATA/bin/notify" --urgent "the build is red"; check_exit 0 $?
is "$(cat "$STUB_LOG.tg")" "tg-send: the build is red" "an urgent one is handed to tg-send as the text"
silent "channel failed"
is "$(jq -r .text "$CC_STATE/notify.jsonl" | tail -1)" "the build is red" "…after it is in the log"
: > "$STUB_LOG.tg"
STUB_TG_FAIL=1 run "$DATA/bin/notify" --urgent "the channel is down"; check_exit 0 $?
says "notify: the telegram channel failed (telegram: chat not found); the message is in the log"
is "$(jq -r .text "$CC_STATE/notify.jsonl" | tail -1)" "the channel is down" "a failing channel leaves the message in the log"
is "$(grep -c . "$STUB_LOG.tg")" 1 "it was tried once"
cc pack doctor telegram --json
is "$(check_row telegram/secret)" "problem,problem" "doctor: both secrets named, not set"
is "$(check_row telegram/tools)" "ok" "doctor: tg-send linked"
cc pack remove telegram; check_exit 0 $?
: > "$STUB_LOG.tg"
run "$DATA/bin/notify" --urgent "after remove"; check_exit 0 $?
is "$(grep -c . "$STUB_LOG.tg")" 0 "the pack off: the channel is not called"
[ ! -e "$DATA/bin/tg-send" ] && ok "tg-send lost its wrapper" || bad "tg-send is still wrapped"
# a manifest with a channel that is not one of its tools is broken
mkdir -p "$WORK/badpack/bad"
printf 'name = "bad"\nsummary = "x"\nversion = "1.0.0"\n[notify]\nchannel = "../bin/evil"\n' > "$WORK/badpack/bad/PACK.toml"
is "$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1] + "/lib"); import contracts; r = contracts.read_pack_manifest(sys.argv[2]); print(r.status)' "$ROOT" "$WORK/badpack/bad/PACK.toml")" "broken" "notify.channel must be bin/<tool>"

# ------------------------------------------------------------------
banner "(12) the vault pack: tools, jobs, a plugin with its own hook"
cc pack add vault --yes; check_exit 0 $?
grep -q '^install obsidian$' "$STUB_LOG.brew" && ok "brew install obsidian (a stub)" || bad "brew log: $(cat "$STUB_LOG.brew")"
says "optionally, a private GitHub repository for the vault"
silent "secrets set"
is "$(enabled)" "vault" "packs.toml: vault is on; it needs no other pack"
for t in vault-setup vault-nightly vault-lint capture transcripts-sync tasks-sync commitments; do [ -x "$DATA/bin/$t" ] && ok "wrapper: $t" || bad "no wrapper for $t"; done
grep -qF "$DATA/current/packs/vault/bin/vault-lint" "$DATA/bin/vault-lint" && ok "vault-lint runs the pack's tool through current" || bad "wrapper: $(cat "$DATA/bin/vault-lint")"
is "$(settings '.enabledPlugins["operator-vault@operator"]')" "true" "settings: operator-vault@operator enabled"
for j in tasks-sync capture daily-note vault-nightly transcripts-sync; do
  [ -f "$HOME/Library/LaunchAgents/local.claude-computer.$j.plist" ] && ok "job plist: $j" || bad "no plist for the job $j"
done
P="$HOME/Library/LaunchAgents/local.claude-computer.transcripts-sync.plist"
grep -qF "<string>$HOME/Library/Application Support/MacParakeet/macparakeet.db</string>" "$P" && ok "the watched file's ~/ is this home" || bad "plist: $(cat "$P")"
P="$HOME/Library/LaunchAgents/local.claude-computer.daily-note.plist"
grep -qF "<integer>6</integer>" "$P" && grep -qF "Bash(commitments brief:*)" "$P" && ok "daily-note: 06:30, and the fence names commitments by name" || bad "plist: $(cat "$P")"
"$DATA/bin/schedule" list > "$WORK/out" 2> "$WORK/err"; check_exit 0 $?
says "vault-nightly"
says "a pack's"
cc pack doctor vault --json; check_exit 0 $?
is "$(check_row vault/job)" "ok,ok,ok,ok,ok" "doctor: five jobs loaded"
is "$(check_row vault/brew)" "ok" "doctor: obsidian is installed"
is "$(check_row vault/account)" "not checked,not checked,not checked" "doctor: the accounts are named, never ok"
# the vault plugin's own SessionStart hook: the pack's tools, only when there is a vault
HOOK="$DATA/current/packs/vault/plugin/hooks/session-start.sh"
mkdir -p "$WORK/hookstub"
printf '#!/bin/sh\necho "tasks-sync ran"\n' > "$WORK/hookstub/tasks-sync"; chmod +x "$WORK/hookstub/tasks-sync"
run "$HOOK"; check_exit 0 $?
is "$(cat "$WORK/out")" "" "no ~/vault: the hook says nothing and runs nothing"
mkdir -p "$HOME/vault"
PATH="$WORK/hookstub:$PATH" run "$HOOK"; check_exit 0 $?
is "$(cat "$WORK/out")" "tasks-sync ran" "a vault: the hook runs tasks-sync"
grep -q "tasks-sync\|transcripts-sync" "$DATA/current/claude/hooks/session-start.sh" && bad "the core's SessionStart hook still calls the vault's tools" || ok "the core's SessionStart hook no longer calls the vault's tools"
cc pack remove vault; check_exit 0 $?
says "removed capture"
says "removed transcripts-sync"
[ ! -e "$DATA/bin/vault-lint" ] && ok "vault-lint lost its wrapper" || bad "vault-lint is still wrapped"
[ ! -f "$HOME/Library/LaunchAgents/local.claude-computer.vault-nightly.plist" ] && ok "the jobs' plists are gone" || bad "a plist is still there"
is "$(settings '.enabledPlugins["operator-vault@operator"]')" "null" "settings: the pack's plugin is no longer enabled"
is "$(enabled)" "" "packs.toml: nothing on"

# ------------------------------------------------------------------
banner "(13) the storage pack: tools that source the pack's own lib, a job, two brew packages"
: > "$STUB_LOG.brew"
cc pack add storage --yes; check_exit 0 $?
grep -q '^install rclone exiftool$' "$STUB_LOG.brew" && ok "brew install rclone exiftool (a stub)" || bad "brew log: $(cat "$STUB_LOG.brew")"
for s in r2.access_key_id r2.secret_access_key r2.endpoint r2.bucket r2-crypt.password r2-crypt.salt; do says "secrets set $s"; done
says "not checked: you need A Cloudflare account with R2 turned on"
for t in archive-push archive-pull camera-ingest resources-sync; do [ -x "$DATA/bin/$t" ] && ok "wrapper: $t" || bad "no wrapper for $t"; done
archive-push --help > "$WORK/out" 2> "$WORK/err"; check_exit 0 $?
says "archive-push"
is "$(settings '.enabledPlugins["operator-storage@operator"]')" "true" "settings: operator-storage@operator enabled"
[ -f "$HOME/Library/LaunchAgents/local.claude-computer.resources-sync.plist" ] && ok "job plist: resources-sync" || bad "no plist for resources-sync"
cc pack doctor storage --json
is "$(check_row storage/secret)" "problem,problem,problem,problem,problem,problem" "doctor: six secrets named, none set"
is "$(check_row storage/brew)" "ok,ok" "doctor: rclone and exiftool installed"
is "$(check_row storage/job)" "ok" "doctor: the job is loaded"
cc pack remove storage; check_exit 0 $?
says "removed resources-sync"
[ ! -e "$DATA/bin/archive-push" ] && ok "archive-push lost its wrapper" || bad "archive-push is still wrapped"
is "$(enabled)" "" "packs.toml: nothing on"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
