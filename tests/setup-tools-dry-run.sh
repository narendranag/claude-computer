#!/usr/bin/env bash
# tests/setup-tools-dry-run.sh — drive setup-tools.sh and macos-defaults.sh with stubs: --help, --dry-run, --check, usage.
#
# Usage: ./tests/setup-tools-dry-run.sh
#
# setup-tools.sh cds into its own directory and reads the real vscode-extensions.txt, so
# these cases run against the real list — only `code` is stubbed, and it is the only
# executable that could mutate anything (an install). Everything else on PATH is a
# hermetic $SYSBIN.
#
# Cases: (i) --dry-run prints the command that would run for each extension not already
# installed, and a "N already installed" summary, and never calls --install-extension ·
# (ii) a real (stubbed) run with one failing extension prints a per-extension result, a
# final summary, and exits non-zero · (iii) --only agent-reach --dry-run prints the pinned
# commit install and the zero-config `install --system`, with no --channels, and runs
# nothing · (iv) without npm or mise the step fails before installing anything · (v) --help and an unknown
# argument · (vi) --check exits 1 while a step has something to do and 0 when none has, and never downloads
# the oh-my-zsh installer · (vii) macos-defaults.sh: --help, usage, --dry-run lists each setting in plain
# words and writes nothing, a run writes only what differs and restarts the Dock and Finder once, a second
# run writes nothing and restarts nothing, --check exits 1 until every setting is set. `defaults` and
# `killall` are stubs: no real default is read or written and no Finder is restarted.
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
# SC2015: `ok` and `bad` never fail, so A && ok || bad is if-then-else here.
# shellcheck disable=SC2015
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
SCRIPT="$ROOT/setup-tools.sh"
[ -x "$SCRIPT" ] || { echo "setup-tools.sh is not executable" >&2; exit 1; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/cc-setup-tools-test.XXXXXX")"
. tests/home.sh
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT

PASS=0
FAIL=0

SYSBIN="$WORK/sysbin"
mkdir -p "$SYSBIN"
SYS_TOOLS="sh bash env cat mkdir rm chmod mktemp printf tr grep sed awk cut head tail
sort uniq wc dirname basename id uname test true false expr mv touch"
for t in $SYS_TOOLS; do
  p="$(command -v "$t" 2>/dev/null)"
  case "$p" in
    /*) ln -sf "$p" "$SYSBIN/$t" ;;
    ?*) : ;;
    *)  printf 'tests/setup-tools-dry-run.sh: required system tool not found: %s\n' "$t" >&2; exit 1 ;;
  esac
done
unset t p

ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
check_exit() { if [ "$1" = "$2" ]; then ok "exit $2"; else bad "exit: want $1, got $2"; fi; }
contains() { if grep -qF -- "$2" "$1"; then ok "says: $2"; else bad "output has no '$2'"; fi; }
log_lacks() { if grep -qF -- "$2" "$1"; then bad "IT RAN: '$2'"; else ok "did not run: $2"; fi; }

stub() {
  local d="$1" n="$2"
  mkdir -p "$d"
  {
    echo '#!/bin/sh'
    # shellcheck disable=SC2016
    printf 'printf %s %s >> "$CC_STUB_LOG"\n' "'%s %s\\n'" "'$n' \"\$*\""
    cat
  } > "$d/$n"
  chmod +x "$d/$n"
}

# code: --list-extensions answers with two real ids from vscode-extensions.txt already
# "installed"; --install-extension succeeds, except for one id when CC_TEST_FAIL_EXT is set.
stub_code() {
  stub "$1" code <<'EOF'
case "$1" in
  --list-extensions) printf 'ms-python.python\neamodio.gitlens\n' ;;
  --install-extension)
    [ -n "${CC_TEST_FAIL_EXT:-}" ] && [ "$2" = "$CC_TEST_FAIL_EXT" ] && exit 1
    exit 0 ;;
esac
EOF
}

n=0
case_new() {
  n=$((n + 1))
  printf '\n(%s) %s\n' "$n" "$1"
  CASE="$WORK/case$n"
  BIN="$CASE/bin"
  OUT="$CASE/out.txt"
  LOG="$CASE/stub.log"
  mkdir -p "$BIN"
  : > "$LOG"
  stub_code "$BIN"
}

run() {
  ( PATH="$BIN:$SYSBIN" CC_STUB_LOG="$LOG" CC_TEST_FAIL_EXT="${CC_TEST_FAIL_EXT:-}" \
    "$SCRIPT" "$@" ) > "$OUT" 2>&1
  rc=$?
}

# =========================================================================
case_new "--dry-run: prints would-run commands, an already-installed summary, installs nothing"
run --dry-run --only vscode
check_exit 0 "$rc"
contains "$OUT" "code --install-extension anthropic.claude-code"
contains "$OUT" "code --install-extension biomejs.biome"
contains "$OUT" "2 already installed"
log_lacks "$LOG" "--install-extension"

# =========================================================================
case_new "a real (stubbed) run: per-extension result, final summary, non-zero on a failed install"
CC_TEST_FAIL_EXT="biomejs.biome"
run --only vscode
check_exit 1 "$rc"
contains "$OUT" "installed: anthropic.claude-code"
contains "$OUT" "failed: biomejs.biome"
contains "$LOG" "code --install-extension biomejs.biome"
contains "$OUT" "failed, 2 already installed"

# =========================================================================
case_new "agent-reach --dry-run: pinned commit, zero-config install, nothing runs"
stub "$BIN" uv < /dev/null
stub "$BIN" npm < /dev/null
run --dry-run --only agent-reach
check_exit 0 "$rc"
pin="$(sed -n 's/^AGENT_REACH_COMMIT="\([0-9a-f]*\)".*/\1/p' "$SCRIPT")"
if [ "${#pin}" -eq 40 ]; then ok "pin is a full commit: $pin"; else bad "AGENT_REACH_COMMIT is not a 40-character commit: '$pin'"; fi
contains "$OUT" "uv tool install --force https://github.com/Panniantong/agent-reach/archive/$pin.zip"
contains "$OUT" "mkdir -p $HOME/.claude/skills"
contains "$OUT" "uv tool install yt-dlp[default]"
contains "$OUT" "agent-reach install --env=auto --system"
if grep -qF -- "--channels" "$OUT"; then bad "dry run passes --channels"; else ok "no --channels"; fi
if grep -qF -- "archive/main" "$OUT"; then bad "installs from main"; else ok "never installs from main"; fi
log_lacks "$LOG" "uv tool install"

# =========================================================================
case_new "agent-reach without npm or mise: fails before installing anything"
stub "$BIN" uv < /dev/null
run --only agent-reach
check_exit 1 "$rc"
contains "$OUT" "npm missing"
log_lacks "$LOG" "uv tool install"

# =========================================================================
case_new "setup-tools.sh --help and usage"
run --help
check_exit 0 "$rc"
contains "$OUT" "Usage: ./setup-tools.sh"
contains "$OUT" "--check"
contains "$OUT" "Exit codes:"
run --bogus
check_exit 2 "$rc"
contains "$OUT" "unknown argument --bogus"

# =========================================================================
runh() { # like run, with a HOME of the case's own: these cases look at files in it
  mkdir -p "$CASE/home"
  ( HOME="$CASE/home" PATH="$BIN:$SYSBIN" CC_STUB_LOG="$LOG" "$SCRIPT" "$@" ) > "$OUT" 2>&1
  rc=$?
}

case_new "--check: 1 while something is left (the dry-run text), 0 when nothing is; no download"
run --check --only vscode
check_exit 1 "$rc"
contains "$OUT" "code --install-extension anthropic.claude-code"
log_lacks "$LOG" "--install-extension"
runh --check --only oh-my-zsh
check_exit 1 "$rc"
contains "$OUT" "the installer at https://raw.githubusercontent.com/ohmyzsh/ohmyzsh"
stub "$BIN" curl < /dev/null
runh --check --only oh-my-zsh
log_lacks "$LOG" "curl"
mkdir -p "$CASE/home/.oh-my-zsh"
runh --check --only oh-my-zsh
check_exit 0 "$rc"
contains "$OUT" "present"
stub "$BIN" macparakeet-cli < /dev/null
runh --check --only macparakeet
check_exit 0 "$rc"

# =========================================================================
stub_defaults() { # a preferences file of "domain|key|value" lines in $CC_DEFAULTS_DB; a write is logged
  stub "$1" defaults <<'EOF'
touch "$CC_DEFAULTS_DB"
case "$1" in
  read) grep -qF "$2|$3|" "$CC_DEFAULTS_DB" || exit 1; grep -F "$2|$3|" "$CC_DEFAULTS_DB" | tail -n 1 | cut -d'|' -f3- ;;
  write) shift; v="$4"; case "$3:$4" in -bool:true) v=1 ;; -bool:false) v=0 ;; esac
    { grep -vF "$1|$2|" "$CC_DEFAULTS_DB"; echo "$1|$2|$v"; } > "$CC_DEFAULTS_DB.new"; mv "$CC_DEFAULTS_DB.new" "$CC_DEFAULTS_DB" ;;
esac
EOF
  stub "$1" killall < /dev/null
}
mac() { # mac <args…>: macos-defaults.sh with the stubs and nothing else
  mkdir -p "$CASE/home"
  ( HOME="$CASE/home" PATH="$BIN:$SYSBIN" CC_STUB_LOG="$LOG" CC_DEFAULTS_DB="$CASE/defaults.db" "$ROOT/macos-defaults.sh" "$@" ) > "$OUT" 2>&1
  rc=$?
}
writes() { grep -c '^defaults write' "$LOG" || true; }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }

case_new "macos-defaults.sh --help and usage"
[ -x "$ROOT/macos-defaults.sh" ] || bad "macos-defaults.sh is not executable"
mac --help
check_exit 0 "$rc"
contains "$OUT" "Usage: ./macos-defaults.sh"
contains "$OUT" "Exit codes:"
mac --bogus
check_exit 2 "$rc"
contains "$OUT" "unknown argument --bogus"
mac --check --dry-run
check_exit 2 "$rc"

# =========================================================================
case_new "macos-defaults.sh --dry-run lists each setting in plain words and writes nothing"
stub_defaults "$BIN"
mac --dry-run
check_exit 0 "$rc"
contains "$OUT" "will change  Dock: hides itself until the pointer reaches it"
contains "$OUT" "will change  Finder: show the path bar"
contains "$OUT" "28 would change"
is "$(writes)" 0 "no defaults write"
log_lacks "$LOG" "killall"
mac --check
check_exit 1 "$rc"
contains "$OUT" "28 of 28 not set yet"
is "$(writes)" 0 "--check wrote nothing either"

# =========================================================================
case_new "macos-defaults.sh writes what differs, once; a second run changes nothing"
stub_defaults "$BIN"
mac
check_exit 0 "$rc"
contains "$OUT" "28 changed, 0 already set"
contains "$LOG" "defaults write com.apple.dock autohide -bool true"
contains "$LOG" "defaults write NSGlobalDomain KeyRepeat -int 2"
contains "$LOG" "killall Finder Dock SystemUIServer"
[ -d "$CASE/home/Pictures/Screenshots" ] && ok "the screenshots folder is in the throwaway HOME" || bad "no screenshots folder"
is "$(writes)" 28 "28 settings written"
: > "$LOG"
mac
check_exit 0 "$rc"
contains "$OUT" "nothing to change, 28 already set"
is "$(writes)" 0 "the second run wrote nothing"
log_lacks "$LOG" "killall"
mac --check
check_exit 0 "$rc"
grep -vF 'com.apple.dock|autohide|' "$CASE/defaults.db" > "$CASE/db.new"; mv "$CASE/db.new" "$CASE/defaults.db"
: > "$LOG"
mac
check_exit 0 "$rc"
contains "$OUT" "1 changed, 27 already set"
is "$(writes)" 1 "one setting changed outside: only that one is written back"

# =========================================================================
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
