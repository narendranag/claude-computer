#!/usr/bin/env bash
# tests/claude-computer.sh — drive bin/claude-computer against a throwaway source repo, data folder,
# instance, HOME and Claude settings, with a stub `claude` that records its arguments.
#
# Usage: ./tests/claude-computer.sh
#
# The "product" is a small synthetic one built in a local repo: the real bin/claude-computer,
# bin/settings-build and the libs they need, plus two toy tools, with tags v1.0.0-test1 and
# v1.0.0-test2 (a third, whose migration fails, and a fourth, whose plugin version disagrees with its
# tag, are made when their cases come). Nothing touches the network, the real data folder, the real
# ~/.claude or an instance.
#
# Cases: (1) install --to the older release: mirror, release folder read-only, current, wrappers that
# run that release, settings built (CC_HOME, CC_PRODUCT, marketplace at `current`, plugin enabled),
# the marketplace added and the plugin installed through the stub · (2) the instance's own bin/ wins
# on PATH · (3) doctor: ok · (4) install again: idempotent, never moves to another release · (5)
# update --check says what is newer and exits 1; no yes and no terminal → 2 · (6) update --to the
# newer release: only the CHANGELOG between the two, the migration run on the instance, wrappers
# rewritten (stale one removed, one that isn't ours kept), settings and plugin moved, previous set ·
# (7) rollback and forward again · (8) a failing migration, a release that fails its own check, an
# unknown tag and a downgrade each leave current alone · (9) a failing plugin step is reported and a
# later install repairs it · (10) doctor finds a stale wrapper, a PATH without the wrappers, a tool
# shadowed by another folder, a settings file that points elsewhere, a plugin at another version, no
# instance; and says "not checked" for the plugin when there is no claude · (11) install without claude
# · (12) version, setup's usage errors (tests/setup.sh runs setup itself), pack and usage errors
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
# SC2015: `ok` and `bad` never fail, so A && ok || bad is if-then-else here.
# shellcheck disable=SC2015
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
CMD="$ROOT/bin/claude-computer"
[ -x "$CMD" ] || { echo "bin/claude-computer is not executable" >&2; exit 1; }
for t in uv jq git tar; do command -v "$t" > /dev/null || { echo "$t is required" >&2; exit 1; }; done

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-command-test.XXXXXX")" && pwd -P)"
. tests/home.sh
HOME_TMP="$CC_HOME"
# Releases are read-only on purpose; make them writable again before removing them.
trap 'chmod -R u+w "$WORK" 2> /dev/null; rm -rf "$WORK" "$HOME_TMP"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
check_exit() { if [ "$1" = "$2" ]; then ok "exit $2"; else bad "exit: want $1, got $2 ($(tail -n 3 "$WORK/err" "$WORK/out" 2> /dev/null | tr '\n' '|'))"; fi; }
says()  { if grep -qF -- "$1" "$WORK/out" "$WORK/err"; then ok "says: $1"; else bad "no '$1' in the output"; fi; }
silent() { if grep -qF -- "$1" "$WORK/out" "$WORK/err"; then bad "says '$1'"; else ok "silent on: $1"; fi; }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
banner() { printf '\n%s\n' "== $1"; }

# The environment: nothing here is a real folder.
export HOME="$WORK/home" CC_DATA="$WORK/data" CC_HOME="$WORK/inst" CLAUDE_CONFIG_DIR="$WORK/cfg"
export XDG_DATA_HOME="$WORK/xdg"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$CLAUDE_CONFIG_DIR"
git config --global init.defaultBranch main
git config --global advice.detachedHead false
DATA="$CC_DATA"
SRC="$WORK/src"

# A stub `claude`: logs its arguments and fakes the marketplace and plugin state in $STUB_STATE. A plugin
# installs or updates to the version of the marketplace folder it was added from, as Claude Code does.
STUB="$WORK/stub"
mkdir -p "$STUB"
export STUB_STATE="$WORK/stub-state" STUB_LOG="$WORK/stub.log"
mkdir -p "$STUB_STATE"
cat > "$STUB/claude" <<'EOF'
#!/bin/sh
echo "$*" >> "$STUB_LOG"
[ "$1" = plugin ] || exit 2
sub="$2"; shift 2
if [ "${STUB_FAIL:-}" = "$sub" ]; then echo "claude: $sub failed (stub)" >&2; exit 1; fi
version() { jq -r .version "$(cat "$STUB_STATE/mkt")/claude/.claude-plugin/plugin.json"; }
case "$sub" in
  marketplace)
    case "$1" in
      list) if [ -f "$STUB_STATE/mkt" ]; then printf '[{"name":"operator","path":"%s"}]\n' "$(cat "$STUB_STATE/mkt")"; else echo '[]'; fi ;;
      add) printf '%s\n' "$2" > "$STUB_STATE/mkt" ;;
      update) [ -f "$STUB_STATE/mkt" ] || exit 1 ;;
    esac ;;
  install) [ -f "$STUB_STATE/mkt" ] || exit 1; version > "$STUB_STATE/version" ;;
  update) [ -f "$STUB_STATE/version" ] || exit 1; version > "$STUB_STATE/version" ;;
  list) if [ -f "$STUB_STATE/version" ]; then printf '[{"id":"operator@operator","version":"%s","scope":"user"}]\n' "$(cat "$STUB_STATE/version")"; else echo '[]'; fi ;;
esac
EOF
chmod +x "$STUB/claude"

# PATH without any claude: uv, and what a script needs to start, linked into one folder.
MIN="$WORK/minbin"
mkdir -p "$MIN"
ln -s "$(command -v uv)" "$MIN/uv"
BASEPATH="$PATH"
INSTBIN="$CC_HOME/bin"
with_claude()    { export PATH="$INSTBIN:$DATA/bin:$STUB:$BASEPATH"; }
without_claude() { export PATH="$INSTBIN:$DATA/bin:$MIN:/usr/bin:/bin"; }
with_claude

# ------------------------------------------------------------------ a source repo
mkdir -p "$SRC/bin" "$SRC/lib" "$SRC/settings" "$SRC/.claude-plugin" "$SRC/claude/.claude-plugin"
cp -p "$ROOT/bin/claude-computer" "$ROOT/bin/settings-build" "$SRC/bin/"
cp -p "$ROOT/lib/cc.py" "$ROOT/lib/cc_setup.py" "$ROOT/lib/cc_packs.py" "$ROOT/lib/contracts.py" "$SRC/lib/"
cp "$ROOT/settings/base.json" "$SRC/settings/"
cp "$ROOT/.claude-plugin/marketplace.json" "$SRC/.claude-plugin/"
cp "$ROOT/claude/.claude-plugin/plugin.json" "$SRC/claude/.claude-plugin/"
cat > "$SRC/bin/hello" <<'EOF'
#!/bin/sh
echo "hello from $(cat "$(dirname "$0")/../.template-version")"
EOF
cp "$SRC/bin/hello" "$SRC/bin/other-tool"
chmod +x "$SRC/bin/hello" "$SRC/bin/other-tool"
printf 'https://example.invalid/claude-computer.git\n' > "$SRC/UPSTREAM"
git -C "$SRC" init -q

release() { # release <tag> — set the plugin version and .template-version to the tag, commit, tag
  jq --arg v "${1#v}" '.version = $v' "$SRC/claude/.claude-plugin/plugin.json" > "$WORK/pj" && cp "$WORK/pj" "$SRC/claude/.claude-plugin/plugin.json"
  printf '%s\n' "$1" > "$SRC/.template-version"
  git -C "$SRC" add -A && git -C "$SRC" commit -q -m "release $1" && git -C "$SRC" tag "$1"
}
printf '# Changelog\n\n## [Unreleased]\n\n## [1.0.0-test1] — 2026-01-01\n\n- the first release\n' > "$SRC/CHANGELOG.md"
release v1.0.0-test1
printf '# Changelog\n\n## [Unreleased]\n\n## [1.0.0-test2] — 2026-01-02\n\n- the second release\n\n## [1.0.0-test1] — 2026-01-01\n\n- the first release\n' > "$SRC/CHANGELOG.md"
rm "$SRC/bin/other-tool"
cp "$SRC/bin/hello" "$SRC/bin/newtool"
mkdir -p "$SRC/migrations"
cat > "$SRC/migrations/v1.0.0-test2.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n%s\n%s\n' "$CC_HOME" "$CC_PRODUCT" "$PWD" >> "$CC_HOME/migrations.log"
EOF
release v1.0.0-test2

# The instance: a git repo with one commit, its own bin/ with its own `hello`.
mkdir -p "$CC_HOME/bin"
printf '#!/bin/sh\necho mine\n' > "$CC_HOME/bin/hello"
chmod +x "$CC_HOME/bin/hello"
git -C "$CC_HOME" init -q
git -C "$CC_HOME" add -A && git -C "$CC_HOME" commit -q -m "instance"
INST_COMMIT="$(git -C "$CC_HOME" rev-parse --short HEAD)"

run() { "$@" > "$WORK/out" 2> "$WORK/err" < /dev/null; RC=$?; return "$RC"; }
cc() { run "$DATA/bin/claude-computer" "$@"; }
settings() { jq -r "$1" "$CLAUDE_CONFIG_DIR/settings.json"; }
cur() { basename "$(readlink "$DATA/current")"; }
stub_version() { cat "$STUB_STATE/version" 2> /dev/null; }
doctor_status() { cc doctor --json > /dev/null; jq -r --arg id "$1" '.checks[] | select(.id == $id) | .status' "$WORK/out"; }

# ------------------------------------------------------------------
banner "(1) install --to the older release"
run "$CMD" install --source "$SRC" --to v1.0.0-test1; check_exit 0 $?
is "$(cur)" "v1.0.0-test1" "current is v1.0.0-test1"
[ -d "$DATA/repo" ] && ok "a mirror in repo/" || bad "no repo/"
is "$(git --git-dir "$DATA/repo" rev-parse --is-bare-repository)" "true" "the mirror is bare"
[ -f "$DATA/releases/v1.0.0-test1/bin/hello" ] && ok "releases/v1.0.0-test1 is checked out" || bad "no release folder"
if [ "$(id -u)" = 0 ]; then ok "(running as root: read-only check skipped)"
else
  if ( : > "$DATA/releases/v1.0.0-test1/new-file" ) 2> /dev/null; then bad "the release folder is writable"; else ok "the release folder is read-only"; fi
  if ( : >> "$DATA/releases/v1.0.0-test1/bin/hello" ) 2> /dev/null; then bad "a file in the release is writable"; else ok "a file in the release is read-only"; fi
fi
is "$("$DATA/bin/hello")" "hello from v1.0.0-test1" "the wrapper runs the current release's tool"
head -2 "$DATA/bin/hello" | tail -1 | grep -q 'Generated by claude-computer' && ok "the wrapper says it is generated" || bad "no marker in the wrapper"
[ -f "$DATA/bin/other-tool" ] && [ -f "$DATA/bin/claude-computer" ] && [ ! -L "$DATA/bin/hello" ] && ok "wrappers, not links, for every tool" || bad "wrappers are missing or are links"
[ ! -e "$DATA/previous" ] && ok "no previous yet" || bad "previous exists after a first install"
is "$(settings '.env.CC_HOME')" "$CC_HOME" "settings env.CC_HOME"
is "$(settings '.env.CC_PRODUCT')" "$DATA/releases/v1.0.0-test1" "settings env.CC_PRODUCT is the resolved release"
is "$(settings '.extraKnownMarketplaces.operator.source.path')" "$DATA/current" "the marketplace is current"
is "$(settings '.extraKnownMarketplaces.operator.source.source')" "directory" "a directory marketplace"
is "$(settings '.enabledPlugins["operator@operator"]')" "true" "operator@operator enabled"
grep -qxF "plugin marketplace add $DATA/current --scope user" "$STUB_LOG" && ok "claude: marketplace add current --scope user" || bad "no marketplace add"
grep -qxF "plugin install operator@operator --scope user" "$STUB_LOG" && ok "claude: plugin install operator@operator --scope user" || bad "no plugin install"
is "$(stub_version)" "1.0.0-test1" "the plugin is at the release's version"
is "$(grep -c 'marketplace add' "$STUB_LOG")" "1" "the marketplace was added once"

banner "(2) the instance's own bin/ wins"
is "$(hello)" "mine" "hello on PATH is the instance's"
is "$("$DATA/bin/hello")" "hello from v1.0.0-test1" "the product's, by its path"

banner "(3) doctor: ok"
cc doctor; check_exit 0 $?
silent "problem  "
says "0 problem"
cc doctor --json; check_exit 0 $?
is "$(jq -r .ok "$WORK/out")" "true" "json: ok"
is "$(jq -r '[.checks[] | select(.status != "ok")] | length' "$WORK/out")" "0" "json: every check ok"
is "$(jq -r '[.checks[].id] | join(",")' "$WORK/out")" "current,wrappers,path,settings,plugin-live,instance" "the checks, in order"

banner "(4) install again: idempotent, and never moves to another release"
before="$(find "$DATA" -type f -not -path '*/repo/*' -not -path '*/releases/*' -exec shasum {} + | sort)"
cc install --source "$SRC"; check_exit 0 $?
is "$(cur)" "v1.0.0-test1" "still on v1.0.0-test1 although v1.0.0-test2 exists"
after="$(find "$DATA" -type f -not -path '*/repo/*' -not -path '*/releases/*' -exec shasum {} + | sort)"
is "$after" "$before" "the wrappers and files are byte for byte the same"
says "(already here)"
is "$(grep -c 'marketplace add' "$STUB_LOG")" "1" "the marketplace was not added again"
cc install --to v1.0.0-test2; check_exit 2 $?
is "$(cur)" "v1.0.0-test1" "install --to another release is refused"

banner "(5) update --check"
cc update --check; check_exit 1 $?
says "v1.0.0-test1 → v1.0.0-test2"
cc update --check --json; check_exit 1 $?
is "$(jq -c '[.current, .newest, .available]' "$WORK/out")" '["v1.0.0-test1","v1.0.0-test2",true]' "json: current, newest, available"
cc update; check_exit 2 $?
says "pass --yes"
is "$(cur)" "v1.0.0-test1" "no yes, no change"
[ ! -d "$DATA/releases/v1.0.0-test2" ] && ok "nothing was checked out" || bad "the release was added without a yes"

banner "(6) update --to the newer release"
cc update --to v1.0.0-test2 --yes; check_exit 0 $?
says "the second release"
silent "the first release"
says "migration: v1.0.0-test2.sh"
is "$(cur)" "v1.0.0-test2" "current moved"
is "$(cat "$DATA/previous")" "v1.0.0-test1" "previous is the release left"
is "$(sed -n 1p "$CC_HOME/migrations.log")" "$CC_HOME" "the migration got CC_HOME"
is "$(sed -n 2p "$CC_HOME/migrations.log")" "$DATA/releases/v1.0.0-test2" "the migration got CC_PRODUCT"
is "$(sed -n 3p "$CC_HOME/migrations.log")" "$CC_HOME" "the migration ran in the instance"
is "$("$DATA/bin/hello")" "hello from v1.0.0-test2" "the wrapper follows current"
[ ! -e "$DATA/bin/other-tool" ] && ok "the stale wrapper is gone" || bad "other-tool is still wrapped"
[ -x "$DATA/bin/newtool" ] && ok "a new tool is wrapped" || bad "newtool has no wrapper"
is "$(settings '.env.CC_PRODUCT')" "$DATA/releases/v1.0.0-test2" "settings env.CC_PRODUCT follows"
is "$(stub_version)" "1.0.0-test2" "the plugin followed"
grep -qxF "plugin marketplace update operator" "$STUB_LOG" && ok "claude: marketplace update operator" || bad "no marketplace update"
grep -qxF "plugin update operator@operator --scope user" "$STUB_LOG" && ok "claude: plugin update operator@operator --scope user" || bad "no plugin update"
[ -d "$DATA/releases/v1.0.0-test1" ] && ok "the old release is kept" || bad "the old release is gone"
cc doctor; check_exit 0 $?
cc update --check; check_exit 0 $?
says "v1.0.0-test2 is up to date"
cc update --yes; check_exit 0 $?
is "$(wc -l < "$CC_HOME/migrations.log" | tr -d ' ')" "3" "the migration ran once"
# A file in bin/ that isn't a generated wrapper is not ours to remove.
printf '#!/bin/sh\n' > "$DATA/bin/keepme"; chmod +x "$DATA/bin/keepme"
cc install; check_exit 0 $?
[ -x "$DATA/bin/keepme" ] && ok "a file that isn't a wrapper is left alone" || bad "keepme was removed"
rm "$DATA/bin/keepme"

banner "(7) rollback, and forward again"
cc rollback; check_exit 2 $?
is "$(cur)" "v1.0.0-test2" "no yes, no change"
cc rollback --yes; check_exit 0 $?
is "$(cur)" "v1.0.0-test1" "back on v1.0.0-test1"
is "$(cat "$DATA/previous")" "v1.0.0-test2" "previous is the release left"
is "$("$DATA/bin/hello")" "hello from v1.0.0-test1" "the wrapper followed"
[ -x "$DATA/bin/other-tool" ] && [ ! -e "$DATA/bin/newtool" ] && ok "the wrappers are the older release's" || bad "wrappers did not follow the rollback"
is "$(settings '.env.CC_PRODUCT')" "$DATA/releases/v1.0.0-test1" "settings followed"
is "$(stub_version)" "1.0.0-test1" "the plugin went back"
cc doctor; check_exit 0 $?
cc rollback --yes; check_exit 0 $?
is "$(cur)" "v1.0.0-test2" "and forward again"
is "$(stub_version)" "1.0.0-test2" "the plugin went forward"
is "$(wc -l < "$CC_HOME/migrations.log" | tr -d ' ')" "3" "a rollback runs no migration"

banner "(8) what leaves current alone"
# A third release whose migration fails.
mkdir -p "$SRC/migrations"
printf '#!/usr/bin/env bash\necho "cannot migrate" >&2\nexit 7\n' > "$SRC/migrations/v1.0.0-test3.sh"
release v1.0.0-test3
cc update --yes; check_exit 1 $?
says "cannot migrate"
says "v1.0.0-test3.sh failed"
is "$(cur)" "v1.0.0-test2" "a failing migration leaves current"
is "$("$DATA/bin/hello")" "hello from v1.0.0-test2" "and the wrappers"
is "$(stub_version)" "1.0.0-test2" "and the plugin"
is "$(cat "$DATA/previous")" "v1.0.0-test1" "and previous"
cc doctor; check_exit 0 $?
# A fourth, on the second release's line, whose plugin version is not its tag.
git -C "$SRC" checkout -q -b other v1.0.0-test2
jq '.version = "9.9.9"' "$SRC/claude/.claude-plugin/plugin.json" > "$WORK/pj" && cp "$WORK/pj" "$SRC/claude/.claude-plugin/plugin.json"
printf 'v1.0.0-test4\n' > "$SRC/.template-version"
git -C "$SRC" add -A && git -C "$SRC" commit -q -m "release v1.0.0-test4" && git -C "$SRC" tag v1.0.0-test4
git -C "$SRC" checkout -q main
cc update --to v1.0.0-test4 --yes; check_exit 1 $?
says "plugin version 9.9.9 is not the release's 1.0.0-test4"
says "did not pass its check"
is "$(cur)" "v1.0.0-test2" "a release that fails its own check leaves current"
cc update --to v1.0.0-nope --yes; check_exit 5 $?
says "no such release"
cc update --to v1.0.0-test1 --yes; check_exit 2 $?
says "older"
is "$(cur)" "v1.0.0-test2" "unknown and older releases leave current"
cc doctor --release "$DATA/releases/v1.0.0-test3"; check_exit 0 $?
cc doctor --release "$DATA/releases/v1.0.0-test4"; check_exit 1 $?
says "problem"

banner "(9) a failing plugin step is reported, and install repairs it"
STUB_FAIL=update run "$DATA/bin/claude-computer" rollback --yes; check_exit 1 $?
says "could not update the plugin"
is "$(cur)" "v1.0.0-test1" "the release switched all the same"
is "$("$DATA/bin/hello")" "hello from v1.0.0-test1" "and its wrappers"
is "$(stub_version)" "1.0.0-test2" "the plugin did not move"
cc doctor; check_exit 1 $?
says "Claude Code has operator@operator 1.0.0-test2, v1.0.0-test1 has 1.0.0-test1"
cc install; check_exit 0 $?
is "$(stub_version)" "1.0.0-test1" "install moved the plugin"
cc doctor; check_exit 0 $?

banner "(10) doctor finds what is wrong"
# a stale wrapper
printf '#!/bin/sh\nexec /nowhere\n' > "$DATA/bin/hello"
cc doctor; check_exit 1 $?
is "$(doctor_status wrappers)" "problem" "wrappers: problem when one is out of step"
cc install > /dev/null 2>&1
is "$(doctor_status wrappers)" "ok" "wrappers: ok after install"
# not on PATH
saved="$PATH"; export PATH="$INSTBIN:$STUB:$BASEPATH"
is "$(doctor_status path)" "problem" "path: problem when the wrappers' folder is not on it"
export PATH="$saved"
# after the instance's bin
export PATH="$DATA/bin:$INSTBIN:$STUB:$BASEPATH"
is "$(doctor_status path)" "problem" "path: problem when the instance's bin comes after the wrappers"
says "your instance's bin/ comes after it"
export PATH="$saved"
# shadowed by another folder
mkdir -p "$WORK/other"; printf '#!/bin/sh\n' > "$WORK/other/newtool"; printf '#!/bin/sh\n' > "$WORK/other/other-tool"; chmod +x "$WORK/other/newtool" "$WORK/other/other-tool"
export PATH="$INSTBIN:$WORK/other:$DATA/bin:$STUB:$BASEPATH"
is "$(doctor_status path)" "problem" "path: problem when another folder is ahead"
says "other-tool"
export PATH="$saved"
is "$(doctor_status path)" "ok" "path: ok again"
# settings pointing elsewhere
cp "$CLAUDE_CONFIG_DIR/settings.json" "$WORK/settings.good"
jq '.env.CC_PRODUCT = "/nowhere"' "$WORK/settings.good" > "$CLAUDE_CONFIG_DIR/settings.json"
is "$(doctor_status settings)" "problem" "settings: problem when CC_PRODUCT is elsewhere"
jq '.env.CC_HOME = "/nowhere"' "$WORK/settings.good" > "$CLAUDE_CONFIG_DIR/settings.json"
is "$(doctor_status settings)" "problem" "settings: problem when CC_HOME is elsewhere"
jq --arg p "$DATA/releases/v1.0.0-test1" '.extraKnownMarketplaces.operator.source.path = $p' "$WORK/settings.good" > "$CLAUDE_CONFIG_DIR/settings.json"
is "$(doctor_status settings)" "problem" "settings: problem when the marketplace is a release folder, not current"
jq '.enabledPlugins["operator@operator"] = false' "$WORK/settings.good" > "$CLAUDE_CONFIG_DIR/settings.json"
is "$(doctor_status settings)" "problem" "settings: problem when the plugin is not enabled"
rm "$CLAUDE_CONFIG_DIR/settings.json"
is "$(doctor_status settings)" "problem" "settings: problem when there is no file"
cp "$WORK/settings.good" "$CLAUDE_CONFIG_DIR/settings.json"
is "$(doctor_status settings)" "ok" "settings: ok again"
# plugin at another version, and not installed
printf '0.0.1\n' > "$STUB_STATE/version"
is "$(doctor_status plugin-live)" "problem" "plugin: problem at another version"
rm "$STUB_STATE/version"
is "$(doctor_status plugin-live)" "problem" "plugin: problem when not installed"
cc install > /dev/null 2>&1
is "$(doctor_status plugin-live)" "ok" "plugin: ok again"
# no claude: not checked, never ok
without_claude
cc doctor --json; check_exit 0 $?
is "$(jq -r '.checks[] | select(.id == "plugin-live") | .status' "$WORK/out")" "not checked" "plugin: not checked without claude"
cc doctor; check_exit 0 $?
says "not checked"
with_claude
# no instance
mv "$CC_HOME" "$WORK/inst.away"
is "$(doctor_status instance)" "problem" "instance: problem when CC_HOME is missing"
mv "$WORK/inst.away" "$CC_HOME"
is "$(doctor_status instance)" "ok" "instance: ok again"
# current is not a release
mv "$DATA/current" "$WORK/current.away"
run "$CMD" doctor; check_exit 1 $?   # the wrappers need current; the checkout's command does not
says "not a link to a release folder"
mv "$WORK/current.away" "$DATA/current"
cc doctor; check_exit 0 $?

banner "(11) install without claude"
without_claude
saved_data="$CC_DATA" saved_cfg="$CLAUDE_CONFIG_DIR"
export CC_DATA="$WORK/data2" CLAUDE_CONFIG_DIR="$WORK/cfg2"
run "$CMD" install --source "$SRC" --to v1.0.0-test1; check_exit 0 $?
says "claude is not installed"
[ -f "$WORK/cfg2/settings.json" ] && ok "the settings were built all the same" || bad "no settings without claude"
is "$(jq -r '.enabledPlugins["operator@operator"]' "$WORK/cfg2/settings.json")" "true" "and declare the plugin"
run "$WORK/data2/bin/claude-computer" doctor --json
is "$(jq -r '.checks[] | select(.id == "plugin-live") | .status' "$WORK/out")" "not checked" "doctor: plugin not checked"
# a fresh install with no --to takes the newest tag (all of them are prereleases here)
export CC_DATA="$WORK/data3" CLAUDE_CONFIG_DIR="$WORK/cfg3"
run "$CMD" install --source "$SRC"; check_exit 0 $?
is "$(basename "$(readlink "$WORK/data3/current")")" "v1.0.0-test4" "a fresh install takes the newest tag"
# a stable tag outranks every prerelease, and --pre brings them back
git -C "$SRC" tag v1.0.0 v1.0.0-test1
export CC_DATA="$WORK/data4" CLAUDE_CONFIG_DIR="$WORK/cfg4"
run "$CMD" install --source "$SRC"; check_exit 0 $?
is "$(basename "$(readlink "$WORK/data4/current")")" "v1.0.0" "the newest stable tag, not the newest prerelease"
git -C "$SRC" tag v1.1.0-rc1 v1.0.0-test1
run "$CMD" update --check --json; check_exit 0 $?
is "$(jq -r .newest "$WORK/out")" "v1.0.0" "update ignores a prerelease of a later version"
run "$CMD" update --check --json --pre; check_exit 1 $?
is "$(jq -r .newest "$WORK/out")" "v1.1.0-rc1" "unless asked with --pre"
# a tag that is not a release is not one
git -C "$SRC" tag not-a-release v1.0.0-test1
export CC_DATA="$WORK/data5" CLAUDE_CONFIG_DIR="$WORK/cfg5"
run "$CMD" install --source "$SRC" --to not-a-release; check_exit 2 $?
export CC_DATA="$saved_data" CLAUDE_CONFIG_DIR="$saved_cfg"
with_claude

banner "(12) version, setup, pack and usage"
cc version; check_exit 0 $?
says "v1.0.0-test1"
says "$INST_COMMIT"
says "1.0.0-test1"
cc version --json; check_exit 0 $?
is "$(jq -c '[.product, .instance, .plugin]' "$WORK/out")" "[\"v1.0.0-test1\",\"$INST_COMMIT\",\"1.0.0-test1\"]" "json: product, instance, plugin"
CC_HOME="$WORK/nowhere" run "$DATA/bin/claude-computer" version --json
is "$(jq -r .instance "$WORK/out")" "no instance" "no instance"
without_claude
cc version --json
is "$(jq -r .plugin "$WORK/out")" "not checked" "plugin not checked without claude"
with_claude
cc setup --repo not-a-slug; check_exit 2 $?
says "OWNER/NAME"
cc setup --repo a/b --no-remote; check_exit 2 $?
cc pack; check_exit 2 $?
says "say what to do: list, add NAME, remove NAME or doctor"
cc; check_exit 2 $?
cc frobnicate; check_exit 2 $?
cc update --bogus; check_exit 2 $?
cc --help; check_exit 0 $?
says "claude-computer update"
CC_DATA="$WORK/empty" run "$CMD" update --check; check_exit 5 $?
says "not installed"
CC_DATA="$WORK/empty" run "$CMD" rollback --yes; check_exit 5 $?
CC_DATA="$WORK/empty" run "$CMD" install --source "$WORK/does-not-exist"; check_exit 5 $?
CC_DATA="$WORK/empty" run "$CMD" install --source "https://127.0.0.1:1/none.git"; check_exit 75 $?

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
