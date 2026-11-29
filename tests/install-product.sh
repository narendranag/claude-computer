#!/usr/bin/env bash
# tests/install-product.sh — run install.sh's phase 5 (the product), the ~/.zshrc block and the
# handover for real, against a throwaway HOME, data folder and Claude settings.
#
# Usage: ./tests/install-product.sh
#
# install.sh's phases 1–4 run Homebrew, so they cannot run here. The test seam
# CC_INSTALL_TEST_ONLY_PRODUCT=1 skips them and runs the rest. The "product" is a small synthetic
# one built in a local repo (the real bin/claude-computer, bin/settings-build and the libs they
# need, two tags), installed from a checkout and from a file:// URL, with a stub `claude`. Nothing
# touches the network, the real HOME, ~/.claude or ~/.local/share.
#
# Cases: (1) --source <checkout> --to: current, wrappers, the block in a ~/.zshrc that already has
# lines of its own · (2) the block puts the instance's bin/ before the product's, once, however often
# it is sourced · (3) install again: the file is byte for byte the same · (4) a damaged block is
# rewritten in place and the lines around it are kept · (5) a block with no closing line, and a
# .zshrc that is a link, are left alone · (6) --source <url> fetches the newest release's installer
# and installs that release · (7) the handover: setup exits 0, 2 and 1, --no-setup, and no terminal
# · (8) a source with no release fails the step and writes no block · (9) an unreachable URL exits
# 75 · (10) the removed flags say so
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no mapfile, no ${x^^}.
# SC2015: `ok` and `bad` never fail, so A && ok || bad is if-then-else here.
# SC2016: the single-quoted shell lines are run by another shell, on purpose.
# shellcheck disable=SC2015,SC2016
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1  # resolved, as install.sh prints it
ROOT="$PWD"
INSTALL="$ROOT/install.sh"
[ -x "$INSTALL" ] || { echo "install.sh is not executable" >&2; exit 1; }
for t in uv jq git tar; do command -v "$t" > /dev/null || { echo "$t is required" >&2; exit 1; }; done

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-install-product.XXXXXX")" && pwd -P)"
. tests/home.sh
HOME_TMP="$CC_HOME"
# Releases are read-only on purpose; make them writable again before removing them.
trap 'chmod -R u+w "$WORK" 2> /dev/null; rm -rf "$WORK" "$HOME_TMP"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
check_exit() { if [ "$1" = "$2" ]; then ok "exit $2"; else bad "exit: want $1, got $2 ($(tail -n 4 "$WORK/out" 2> /dev/null | tr '\n' '|'))"; fi; }
says()  { if grep -qF -- "$1" "$WORK/out"; then ok "says: $1"; else bad "no '$1' in the output"; fi; }
silent() { if grep -qF -- "$1" "$WORK/out"; then bad "says '$1'"; else ok "silent on: $1"; fi; }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
banner() { printf '\n%s\n' "== $1"; }

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_NOSYSTEM=1 NO_COLOR=1
unset CC_DATA XDG_DATA_HOME CC_SOURCE CC_PRODUCT

# A stub `claude`: logs its arguments and fakes the marketplace and plugin state in $STUB_STATE.
STUB="$WORK/stub"
mkdir -p "$STUB"
export STUB_STATE="$WORK/stub-state" STUB_LOG="$WORK/stub.log"
mkdir -p "$STUB_STATE"
cat > "$STUB/claude" <<'EOF'
#!/bin/sh
echo "$*" >> "$STUB_LOG"
[ "$1" = plugin ] || exit 2
sub="$2"; shift 2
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

# A stub `setup`, run as `<it> setup`: records that it ran and exits with $SETUP_EXIT.
cat > "$STUB/fake-setup" <<'EOF'
#!/bin/sh
echo "setup ran: $*" >> "$STUB_LOG"
exit "${SETUP_EXIT:-0}"
EOF
chmod +x "$STUB/fake-setup"

# ------------------------------------------------------------------ a source repo
SRC="$WORK/src"
mkdir -p "$SRC/bin" "$SRC/lib" "$SRC/settings" "$SRC/.claude-plugin" "$SRC/claude/.claude-plugin"
cp -p "$ROOT/bin/claude-computer" "$ROOT/bin/settings-build" "$SRC/bin/"
cp -p "$ROOT/lib/cc.py" "$ROOT/lib/cc_packs.py" "$ROOT/lib/contracts.py" "$SRC/lib/"
cp "$ROOT/settings/base.json" "$SRC/settings/"
cp "$ROOT/.claude-plugin/marketplace.json" "$SRC/.claude-plugin/"
cp "$ROOT/claude/.claude-plugin/plugin.json" "$SRC/claude/.claude-plugin/"
printf '#!/bin/sh\necho "hello from $(cat "$(dirname "$0")/../.template-version")"\n' > "$SRC/bin/hello"
chmod +x "$SRC/bin/hello"
printf 'https://example.invalid/claude-computer.git\n' > "$SRC/UPSTREAM"
git -C "$SRC" init -q -b main
release() { # release <tag> — set the plugin version and .template-version to the tag, commit, tag
  jq --arg v "${1#v}" '.version = $v' "$SRC/claude/.claude-plugin/plugin.json" > "$WORK/pj" && cp "$WORK/pj" "$SRC/claude/.claude-plugin/plugin.json"
  printf '%s\n' "$1" > "$SRC/.template-version"
  printf '# Changelog\n\n## [Unreleased]\n\n## [%s]\n' "${1#v}" > "$SRC/CHANGELOG.md"
  git -C "$SRC" add -A && git -C "$SRC" commit -q -m "release $1" && git -C "$SRC" tag "$1"
}
release v1.0.0-test1
release v1.0.0-test2

# A source with no release tag at all.
NOTAG="$WORK/notag"
git clone -q "$SRC" "$NOTAG" && git -C "$NOTAG" tag -d v1.0.0-test1 v1.0.0-test2 > /dev/null

# ------------------------------------------------------------------ a machine
BASEPATH="$PATH"
machine() { # machine <name> — a fresh throwaway HOME for one case
  export HOME="$WORK/$1"
  export CLAUDE_CONFIG_DIR="$HOME/.claude"
  mkdir -p "$HOME"
  rm -rf "$STUB_STATE"; mkdir -p "$STUB_STATE"
  export PATH="$STUB:$BASEPATH"
  : > "$STUB_LOG"
}
# The installer in its test seam. CC_HOME is the instance and is not created by the installer.
installer() { # installer <args…> → $WORK/out, exit status returned
  env -u CC_HOME CC_INSTALL_TEST_ONLY_PRODUCT=1 CC_INSTALL_TEST_TTY=1 \
    CC_INSTALL_TEST_SETUP_BIN="$STUB/fake-setup" "$INSTALL" "$@" < /dev/null > "$WORK/out" 2>&1
}
count_blocks() { grep -c '^# >>> claude-computer >>>$' "$1" 2> /dev/null || true; }

# ------------------------------------------------------------------ (1)
banner "(1) --source <checkout> --to: the product, and the block in a .zshrc that has lines of its own"
machine m1
printf '# my own\nalias gs="git status"\nexport EDITOR=vim\n' > "$HOME/.zshrc"
installer --yes --no-setup --source "$SRC" --to v1.0.0-test1 --pre
check_exit 0 $?
says "5/5 The product"
says "Installing the product from the checkout at $SRC"
D="$HOME/.local/share/claude-computer"
is "$(readlink "$D/current")" "releases/v1.0.0-test1" "current is the release asked for"
[ -x "$D/bin/claude-computer" ] && ok "the claude-computer wrapper is in $D/bin" || bad "no wrapper in $D/bin"
[ -x "$D/bin/hello" ] && ok "the release's tools are wrapped" || bad "no hello wrapper"
is "$(count_blocks "$HOME/.zshrc")" 1 "one block in .zshrc"
is "$(head -n 3 "$HOME/.zshrc" | tr '\n' '|')" '# my own|alias gs="git status"|export EDITOR=vim|' "the lines that were there are still first, untouched"
grep -qF 'export CC_HOME="${CC_HOME:-$HOME/claude-computer}"' "$HOME/.zshrc" && ok "CC_HOME is exported, defaulting to \$HOME/claude-computer" || bad "no CC_HOME line"
grep -qF '"${CC_DATA:-$HOME/.local/share/claude-computer}/bin"' "$HOME/.zshrc" && ok "the data folder is written with \$HOME, not an absolute path" || bad "the data folder is not relative to HOME in the block"
says "Next: open a new terminal window, then run claude-computer setup."
grep -q 'setup ran' "$STUB_LOG" && bad "--no-setup ran setup" || ok "--no-setup did not run setup"

# ------------------------------------------------------------------ (2)
banner "(2) sourcing the block: the instance's bin/ first, the product's next, each once"
mkdir -p "$HOME/claude-computer/bin"
printf '#!/bin/sh\necho mine\n' > "$HOME/claude-computer/bin/hello"; chmod +x "$HOME/claude-computer/bin/hello"
got="$(env -i HOME="$HOME" PATH=/usr/bin:/bin bash -c 'source "$HOME/.zshrc"; source "$HOME/.zshrc"; printf "%s|%s" "$CC_HOME" "$PATH"')"
want="$HOME/claude-computer|$HOME/claude-computer/bin:$D/bin:/usr/bin:/bin"
is "$got" "$want" "CC_HOME set; PATH is instance bin, product bin, then the rest — after sourcing twice"
is "$(env -i HOME="$HOME" PATH=/usr/bin:/bin bash -c 'source "$HOME/.zshrc"; hello')" "mine" "the instance's own tool wins"
rm -rf "$HOME/claude-computer"
got="$(env -i HOME="$HOME" PATH=/usr/bin:/bin bash -c 'source "$HOME/.zshrc"; printf "%s" "$PATH"')"
is "$got" "$D/bin:/usr/bin:/bin" "no instance folder yet: only the product's bin is added"
# The dotfiles' own PATH lines do the same, and the two together add nothing twice.
got="$(env -i HOME="$HOME" PATH=/usr/bin:/bin bash -c 'source "$HOME/.zshrc"; eval "$(sed -n "/^# --- PATH: your instance/,/^# --- History/p" "$1")"; printf "%s" "$PATH"' _ "$ROOT/dotfiles/zshrc")"
is "$got" "$D/bin:/usr/bin:/bin" "dotfiles/zshrc lines after the block: the product bin is still there once"

# ------------------------------------------------------------------ (3)
banner "(3) install again: idempotent"
cp "$HOME/.zshrc" "$WORK/zshrc.before"
installer --yes --no-setup --source "$SRC" --to v1.0.0-test1 --pre
check_exit 0 $?
cmp -s "$HOME/.zshrc" "$WORK/zshrc.before" && ok ".zshrc is byte for byte the same" || bad ".zshrc changed on a second run"
says "already has the block, up to date"
is "$(readlink "$D/current")" "releases/v1.0.0-test1" "still on the same release"

# ------------------------------------------------------------------ (4)
banner "(4) a damaged block is rewritten in place; the lines around it are kept"
sed -i.bak 's|^export PATH$|export PATH # tampered|' "$HOME/.zshrc" && rm -f "$HOME/.zshrc.bak"
printf 'alias after=true\n' >> "$HOME/.zshrc"
installer --yes --no-setup --source "$SRC" --to v1.0.0-test1 --pre
check_exit 0 $?
says "Updated the claude-computer block"
grep -q tampered "$HOME/.zshrc" && bad "the damaged line is still there" || ok "the block is as it was written"
is "$(count_blocks "$HOME/.zshrc")" 1 "still one block"
is "$(tail -n 1 "$HOME/.zshrc")" "alias after=true" "the line after the block is kept"
is "$(head -n 1 "$HOME/.zshrc")" "# my own" "the line before it too"

# ------------------------------------------------------------------ (5)
banner "(5) a block with no closing line, and a .zshrc that is a link, are left alone"
machine m5
printf '# >>> claude-computer >>>\nexport KEEP=me\n' > "$HOME/.zshrc"
cp "$HOME/.zshrc" "$WORK/zshrc.before"
installer --yes --no-setup --source "$SRC" --to v1.0.0-test1 --pre
check_exit 0 $?
cmp -s "$HOME/.zshrc" "$WORK/zshrc.before" && ok ".zshrc untouched" || bad ".zshrc was changed"
says "has the opening line of the claude-computer block but not the closing one"
machine m5b
mkdir -p "$HOME/dotfiles"; printf '# dotfiles\n' > "$HOME/dotfiles/zshrc"; ln -s "$HOME/dotfiles/zshrc" "$HOME/.zshrc"
installer --yes --no-setup --source "$SRC" --to v1.0.0-test1 --pre
check_exit 0 $?
[ -L "$HOME/.zshrc" ] && ok ".zshrc is still a link" || bad "the link was replaced"
is "$(cat "$HOME/dotfiles/zshrc")" "# dotfiles" "the file behind the link is untouched"
says "is a link (your dotfiles, from setup)"

# ------------------------------------------------------------------ (6)
banner "(6) --source <url>: the installer comes from the newest release, which is then installed"
machine m6
installer --yes --no-setup --pre --source "file://$SRC"
check_exit 0 $?
says "Release: v1.0.0-test2"
D="$HOME/.local/share/claude-computer"
is "$(readlink "$D/current")" "releases/v1.0.0-test2" "the newest release is current"
is "$(count_blocks "$HOME/.zshrc")" 1 "the block was written to a .zshrc that did not exist"
leftover=""
for f in "${TMPDIR:-/tmp}"/cc-install.*; do [ -e "$f" ] && leftover="$f"; done
[ -z "$leftover" ] && ok "no temporary clone left behind" || bad "the temporary clone of the installer was left behind: $leftover"
machine m6b
installer --yes --no-setup --source "file://$SRC" --to v1.0.0-test1 --pre
check_exit 0 $?
says "Release: v1.0.0-test1"
is "$(readlink "$HOME/.local/share/claude-computer/current")" "releases/v1.0.0-test1" "--to picks the release"

# ------------------------------------------------------------------ (7)
banner "(7) the handover to setup"
machine m7
SETUP_EXIT=0 installer --yes --source "$SRC" --to v1.0.0-test1 --pre
check_exit 0 $?
grep -q '^setup ran: setup$' "$STUB_LOG" && ok "ran \`setup\`" || bad "setup was not run"
says "setup is done."
says "claude-computer setup"
machine m7b
SETUP_EXIT=2 installer --yes --source "$SRC" --to v1.0.0-test1 --pre
check_exit 0 $?
says "is not ready yet"
silent "failed during"
machine m7c
SETUP_EXIT=1 installer --yes --source "$SRC" --to v1.0.0-test1 --pre
check_exit 1 $?
says "claude-computer setup stopped (exit 1)"
says "safe to run again"
machine m7d
env -u CC_HOME -u CC_INSTALL_TEST_TTY CC_INSTALL_TEST_ONLY_PRODUCT=1 CC_INSTALL_TEST_SETUP_BIN="$STUB/fake-setup" \
  "$INSTALL" --yes --source "$SRC" --to v1.0.0-test1 --pre < /dev/null > "$WORK/out" 2>&1
code=$?
# No terminal: a real run is refused before anything changes.
check_exit 2 $code
says "no terminal on stdin"
[ -e "$HOME/.local/share/claude-computer" ] && bad "something was installed with no terminal" || ok "nothing installed with no terminal"

# ------------------------------------------------------------------ (8)
banner "(8) a source with no release: the step fails and no block is written"
machine m8
installer --yes --no-setup --source "$NOTAG"
check_exit 1 $?
says "claude-computer install stopped"
[ -e "$HOME/.zshrc" ] && bad "a .zshrc was written for an install that failed" || ok "no .zshrc written"
machine m8b
installer --yes --no-setup --source "$WORK/does-not-exist"
check_exit 2 $?
says "no such folder, and not a URL"
machine m8c
mkdir -p "$WORK/empty"
installer --yes --no-setup --source "$WORK/empty"
check_exit 1 $?
says "is not a claude-computer checkout"

# ------------------------------------------------------------------ (9)
banner "(9) an unreachable URL: try later, exit 75"
machine m9
installer --yes --no-setup --source "file://$WORK/does-not-exist"
check_exit 75 $?
says "Try again in a minute"
[ -e "$HOME/.zshrc" ] && bad "a .zshrc was written" || ok "no .zshrc written"

# ------------------------------------------------------------------ (10)
banner "(10) the flags that are gone say so"
machine m10
for f in "--name x" "--dir /tmp/x" "--public-clone"; do
  # shellcheck disable=SC2086  # the flag and its value are meant to split
  installer --yes $f
  check_exit 2 $?
  says "is gone in 1.0"
done

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
