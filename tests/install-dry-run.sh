#!/usr/bin/env bash
# tests/install-dry-run.sh — drive install.sh through simulated machines: phases 1–4 (the tools) on
# stubs, and phase 5 (the product) as a plan. The product itself is installed for real, in a
# throwaway HOME, by tests/install-product.sh.
#
# Usage: ./tests/install-dry-run.sh
#
# Every case builds a temporary PATH of stub executables over a hermetic $SYSBIN — symlinks
# to a named list of system tools and nothing else — a throwaway HOME, and points the installer's
# CC_INSTALL_TEST_* probes at temporary files, so nothing on the real machine is read or
# written, and no tool the runner happens to have installed can leak into a case that is
# meant to lack it. Each stub appends its own invocation to $CC_STUB_LOG, which carries the two
# assertions that matter most: in --dry-run no mutating command ran, and before the Command
# Line Tools are installed no /usr/bin Xcode shim was invoked.
#
# Cases: (i) nothing installed · (ii) everything installed and authed · (iii) brew present
# but not on PATH · (iv) the product is already installed and the instance is there · (v) stdin
# is not a terminal, for a real run and for a dry one · (vi) Linux · (vii) bad arguments, and the
# flags that are gone · (viii) --source: a checkout, a URL, --to and --pre in the plan · (ix) a
# stale developer path never touches the shim · (x) a dry run leaves ~/.zshrc as it was, and
# says what it would add · (xi) a ~/.zshrc that is a link is named and left alone · (xii) the
# installer asks no question and creates no repo
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
# SC2016, SC2088: the literals here are text the installer prints (~, $HOME), not expressions.
# shellcheck disable=SC2016,SC2088
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1  # resolved: install.sh prints resolved paths (macOS /var -> /private/var)
INSTALL="$PWD/install.sh"
[ -x "$INSTALL" ] || { echo "install.sh is not executable" >&2; exit 1; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/cc-install-test.XXXXXX")"
. tests/home.sh
HOME_TMP="$CC_HOME"
trap 'rm -rf "$WORK" "$HOME_TMP"' EXIT

PASS=0
FAIL=0

# ---- the hermetic system PATH ---------------------------------------------
# A case's PATH used to end in /usr/bin:/bin, which meant every case inherited whatever the
# machine running the tests happened to have. GitHub's ubuntu images ship a real `gh` at
# /usr/bin/gh, so case (i) — "nothing installed" — was handed a GitHub CLI it was supposed
# to lack, and failed there while passing on a Mac, where gh lives in /opt/homebrew/bin.
#
# So every case runs on $SYSBIN instead: symlinks to a named list of system tools, and
# nothing else. Anything the installer probes for and the case has not stubbed is genuinely
# absent, identically on macOS and on Linux.
SYSBIN="$WORK/sysbin"
mkdir -p "$SYSBIN"

# What install.sh, /bin/sh and the stubs actually run. Deliberately NOT here — each is
# either stubbed per case or has to be missing for the case to mean anything:
#   gh git brew claude uv xcode-select clang python3 make sw_vers security curl
SYS_TOOLS="sh bash env cat ls mkdir rm ln chmod touch mktemp date sleep
awk sed grep cut tr head tail sort uniq wc tee stat dirname basename
id uname df expr printf test true false readlink"

for t in $SYS_TOOLS; do
  p="$(command -v "$t" 2>/dev/null)"
  case "$p" in
    /*) ln -sf "$p" "$SYSBIN/$t" ;;
    # A shell builtin or keyword: always available, nothing to link.
    ?*) : ;;
    *)  printf 'tests/install-dry-run.sh: required system tool not found: %s\n' "$t" >&2
        exit 1 ;;
  esac
done
unset t p

ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }

check_exit() { # check_exit <want> <got>
  if [ "$1" = "$2" ]; then ok "exit $2"; else bad "exit: want $1, got $2"; fi
}
contains() { # contains <file> <needle>
  if grep -qF -- "$2" "$1"; then ok "says: $2"; else bad "output has no '$2'"; fi
}
absent() { # absent <file> <needle>
  if grep -qF -- "$2" "$1"; then bad "output should not say '$2'"; else ok "silent on: $2"; fi
}
log_lacks() { # log_lacks <logfile> <needle> — the mutation assertion
  if grep -qF -- "$2" "$1"; then bad "DRY RUN RAN IT: '$2'"; else ok "did not run: $2"; fi
}

# stub <dir> <name>, body on stdin. Every stub logs itself first.
stub() {
  local d="$1" n="$2"
  mkdir -p "$d"
  {
    echo '#!/bin/sh'
    # The single quotes are deliberate: this is the stub's source, expanded when it runs.
    # shellcheck disable=SC2016
    printf 'printf %s %s >> "$CC_STUB_LOG"\n' "'%s %s\\n'" "'$n' \"\$*\""
    cat
  } > "$d/$n"
  chmod +x "$d/$n"
}

# The one network tool, stubbed once for every case: nothing here may reach the internet,
# and a case that tried would otherwise really download the Homebrew installer. It logs, so
# assert_no_mutation sees it, and fails, so the case does too.
stub "$SYSBIN" curl <<'EOF'
echo "tests: curl was invoked for real" >&2
exit 1
EOF

# The three /usr/bin tools whose absence means "no Command Line Tools". They have to be
# shadowed by failing stubs, because a real macOS has them on PATH whatever we do.
stub_no_clt() {
  local d="$1"
  stub "$d" xcode-select <<'EOF'
exit 2
EOF
  stub "$d" git <<'EOF'
exit 127
EOF
  stub "$d" clang <<'EOF'
exit 127
EOF
}

# stub_clt <bindir> <devdir> — a machine that HAS the tools. install.sh checks the developer
# directory on disk before it dares execute git or clang, so the fake xcode-select has to
# point at a directory that really holds them. A hard-coded /Library/Developer path would
# pass on a developer's Mac and fail on CI, which is the bug this argument prevents.
stub_clt() {
  local d="$1" dev="$2"
  mkdir -p "$dev/usr/bin"
  printf '#!/bin/sh\nexit 0\n' > "$dev/usr/bin/git"
  printf '#!/bin/sh\nexit 0\n' > "$dev/usr/bin/clang"
  chmod +x "$dev/usr/bin/git" "$dev/usr/bin/clang"
  stub "$d" xcode-select <<EOF
case "\$1" in
  -p) echo "$dev"; exit 0 ;;
  --install) echo "xcode-select: note: Command Line Tools are already installed" >&2; exit 1 ;;
esac
exit 0
EOF
  stub "$d" git <<'EOF'
case "$*" in
  --version) echo "git version 2.48.0"; exit 0 ;;
  "config --global user.name")  echo "A Person"; exit 0 ;;
  "config --global user.email") echo "you@example.com"; exit 0 ;;
esac
exit 0
EOF
  stub "$d" clang <<'EOF'
echo "Apple clang version 17.0.0"
exit 0
EOF
}

# A brew that answers `shellenv`, `list --cask` and swallows installs.
stub_brew() { # stub_brew <dir> <has-claude-cask: yes|no>
  local d="$1" cask="$2"
  stub "$d" brew <<EOF
case "\$*" in
  shellenv) echo 'export CC_FAKE_BREW=1' ;;
  "list --cask claude-code") [ "$cask" = yes ] && exit 0 || exit 1 ;;
esac
exit 0
EOF
}

# gh: <dir> <authed: yes|no>. The installer no longer asks gh about repos, so a log line
# for `gh repo …` would be a bug (assert_no_mutation).
stub_gh() {
  local d="$1" authed="$2"
  stub "$d" gh <<EOF
case "\$*" in
  "auth status")        [ "$authed" = yes ] && exit 0 || exit 1 ;;
  "api user --jq .login") [ "$authed" = yes ] && { echo octocat; exit 0; }; exit 1 ;;
esac
exit 0
EOF
}

stub_uv() { stub "$1" uv <<'EOF'
exit 0
EOF
}

# Common environment for every dry-run case. Exported by run_installer's caller.
base_env() {
  export CC_INSTALL_TEST_TTY=1
  export CC_INSTALL_TEST_UNAME_S=Darwin
  export CC_INSTALL_TEST_ARCH=arm64
  export CC_INSTALL_TEST_OS_VERSION=15.6
  export CC_INSTALL_TEST_SKIP_NET=1
  export CC_INSTALL_TEST_ADMIN=yes
  export CC_INSTALL_TEST_DISK_KB=200000000
  export NO_COLOR=1
  export CC_INSTALL_TEMPLATE=example/claude-computer
  # A throwaway HOME for the case, so what the installer reads and would write is not this
  # machine's: its data folder, ~/.zshrc and instance. The instance folder is not made.
  export HOME="${D:-$WORK}/home"
  mkdir -p "$HOME"
  export CC_HOME="$HOME/claude-computer"
  unset CC_DATA XDG_DATA_HOME CC_SOURCE
}

# The commands that would change the machine. None may appear in a dry run's stub log.
assert_no_mutation() { # assert_no_mutation <logfile>
  log_lacks "$1" "xcode-select --install"
  log_lacks "$1" "brew install"
  log_lacks "$1" "gh repo create"
  log_lacks "$1" "gh repo clone"
  log_lacks "$1" "git ls-remote"
  log_lacks "$1" "claude-computer install"
  log_lacks "$1" "claude-computer setup"
  log_lacks "$1" "gh auth login"
  log_lacks "$1" "git clone"
  log_lacks "$1" "curl -fsSL https://raw.githubusercontent.com/Homebrew/install"
}

# On a Mac without the Command Line Tools, /usr/bin/git, /usr/bin/clang and /usr/bin/python3
# are one shim binary that opens the "install developer tools" GUI dialog when *invoked*.
# Before step 1 has finished, install.sh must not execute any of them — a dialog during
# preflight, or during a --dry-run that promised to ask nothing, is the bug this catches.
assert_no_shim_invoked() { # assert_no_shim_invoked <logfile>
  local t
  for t in git clang python3 make; do
    if grep -q "^$t " "$1" 2>/dev/null; then
      bad "POPPED THE XCODE DIALOG: ran $t before the tools were installed"
    else
      ok "never invoked the $t shim"
    fi
  done
}

banner() { printf '\n%s\n' "== $1"; }

# --------------------------------------------------------------------------
banner "(i) nothing installed"
D="$WORK/i"; mkdir -p "$D"
export CC_STUB_LOG="$D/log"; : > "$CC_STUB_LOG"
stub_no_clt "$D/bin"
base_env
export CC_INSTALL_TEST_BREW_PREFIXES="$D/no-brew"
export CC_INSTALL_TEST_CLAUDE_NATIVE="$D/no-claude"
export CC_INSTALL_TEST_ZPROFILE="$D/zprofile"
PATH="$D/bin:$SYSBIN" "$INSTALL" --dry-run < /dev/null > "$D/out" 2>&1
check_exit 0 $?
contains "$D/out" "→ Xcode Command Line Tools"
contains "$D/out" "→ Homebrew"
contains "$D/out" "→ gh (brew install gh)"
contains "$D/out" "→ Claude Code (brew install --cask claude-code)"
contains "$D/out" "→ uv (brew install uv)"
contains "$D/out" "https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh"
contains "$D/out" "https://github.com/example/claude-computer.git   (the product: its newest release)"
contains "$D/out" "5/5 The product"
contains "$D/out" "git ls-remote --tags --refs https://github.com/example/claude-computer.git"
contains "$D/out" "git clone --quiet --depth 1 --branch <newest release> https://github.com/example/claude-computer.git"
contains "$D/out" "bin/claude-computer install --source https://github.com/example/claude-computer.git"
contains "$D/out" "~/.local/share/claude-computer/bin/claude-computer setup"
absent   "$D/out" "gh repo create"
absent   "$D/out" "pbcopy"
absent   "$D/out" "FIRST-PROMPT"
contains "$D/out" "dry run — nothing on this machine will change."
absent   "$D/out" "Proceed?"
if [ -e "$D/zprofile" ]; then bad "dry run wrote the zprofile"; else ok "left the zprofile alone"; fi
if [ -e "$D/home/.zshrc" ]; then bad "dry run wrote ~/.zshrc"; else ok "left ~/.zshrc alone"; fi
contains "$D/out" "git identity — checked once the Command Line Tools are in"
assert_no_mutation "$CC_STUB_LOG"
assert_no_shim_invoked "$CC_STUB_LOG"

# --------------------------------------------------------------------------
banner "(ii) everything installed and authed"
D="$WORK/ii"; mkdir -p "$D/bin"
export CC_STUB_LOG="$D/log"; : > "$CC_STUB_LOG"
stub_clt "$D/bin" "$D/dev"
stub_brew "$D/bin" yes
stub_gh "$D/bin" yes
stub_uv "$D/bin"
stub "$D/bin" claude <<'EOF'
exit 0
EOF
base_env
export CC_INSTALL_TEST_BREW_PREFIXES="$D/bin/brew"
export CC_INSTALL_TEST_CLAUDE_NATIVE="$D/no-claude"
export CC_INSTALL_TEST_ZPROFILE="$D/zprofile"
# shellcheck disable=SC2016  # a literal profile line, not an expression to expand here
printf 'eval "%s"\n' '$(/opt/homebrew/bin/brew shellenv)' > "$D/zprofile"
PATH="$D/bin:$SYSBIN" "$INSTALL" --dry-run --yes > "$D/out" 2>&1
check_exit 0 $?
contains "$D/out" "✓ Xcode Command Line Tools"
contains "$D/out" "✓ Homebrew"
contains "$D/out" "✓ gh is logged in as octocat"
contains "$D/out" "✓ Claude Code"
contains "$D/out" "✓ uv"
contains "$D/out" "✓ git identity: A Person <you@example.com>"
contains "$D/out" "already loads brew"
contains "$D/out" "already installed — not adding a second copy"
absent   "$D/out" "brew install uv"
absent   "$D/out" "Proceed?"
assert_no_mutation "$CC_STUB_LOG"

# --------------------------------------------------------------------------
banner "(iii) brew installed but not on PATH"
D="$WORK/iii"; mkdir -p "$D/bin" "$D/offpath"
export CC_STUB_LOG="$D/log"; : > "$CC_STUB_LOG"
stub_clt "$D/bin" "$D/dev"
stub_brew "$D/offpath" no        # the binary exists, but $D/offpath is not on PATH
stub_gh "$D/bin" yes
base_env
export CC_INSTALL_TEST_BREW_PREFIXES="$D/offpath/brew"
export CC_INSTALL_TEST_CLAUDE_NATIVE="$D/no-claude"
export CC_INSTALL_TEST_ZPROFILE="$D/zprofile"
PATH="$D/bin:$SYSBIN" "$INSTALL" --dry-run --yes > "$D/out" 2>&1
check_exit 0 $?
contains "$D/out" "installed but not on your PATH"
contains "$D/out" "Adding the line Homebrew asks for"
contains "$D/out" "$D/offpath/brew shellenv"
contains "$D/out" "→ uv (brew install uv)"
contains "$D/out" "$D/offpath/brew install uv"      # uv comes through the brew the run found, not PATH's
if [ -e "$D/zprofile" ]; then bad "dry run wrote the zprofile"; else ok "left the zprofile alone"; fi
assert_no_mutation "$CC_STUB_LOG"

# --------------------------------------------------------------------------
banner "(iv) the product is already installed, the block is there and the instance exists"
D="$WORK/iv"; mkdir -p "$D/bin"
export CC_STUB_LOG="$D/log"; : > "$CC_STUB_LOG"
stub_clt "$D/bin" "$D/dev"
stub_brew "$D/bin" yes
stub_gh "$D/bin" yes
stub_uv "$D/bin"
stub "$D/bin" claude <<'EOF'
exit 0
EOF
base_env
mkdir -p "$HOME/.local/share/claude-computer/releases/v1.0.0" "$HOME/claude-computer"
ln -s releases/v1.0.0 "$HOME/.local/share/claude-computer/current"
printf '# >>> claude-computer >>>\n# <<< claude-computer <<<\n' > "$HOME/.zshrc"
export CC_INSTALL_TEST_BREW_PREFIXES="$D/bin/brew"
export CC_INSTALL_TEST_CLAUDE_NATIVE="$D/no-claude"
export CC_INSTALL_TEST_ZPROFILE="$D/zprofile"
PATH="$D/bin:$SYSBIN" "$INSTALL" --dry-run --yes > "$D/out" 2>&1
check_exit 0 $?
contains "$D/out" "claude-computer is already installed (~/.local/share/claude-computer, release v1.0.0)"
contains "$D/out" "repairs the wiring"
contains "$D/out" "the claude-computer block in ~/.zshrc"
contains "$D/out" "~/claude-computer is already there"
contains "$D/out" "never overwrites it"
absent   "$D/out" "gh repo create"
assert_no_mutation "$CC_STUB_LOG"

# --------------------------------------------------------------------------
banner "(v) stdin is not a terminal"
D="$WORK/v"; mkdir -p "$D/bin"
export CC_STUB_LOG="$D/log"; : > "$CC_STUB_LOG"
stub_no_clt "$D/bin"
base_env
export CC_INSTALL_TEST_BREW_PREFIXES="$D/no-brew"
export CC_INSTALL_TEST_CLAUDE_NATIVE="$D/no-claude"
export CC_INSTALL_TEST_ZPROFILE="$D/zprofile"
unset CC_INSTALL_TEST_TTY

# A real run refuses: the Homebrew installer, gh auth login and setup all need the terminal.
"$INSTALL" --yes < /dev/null > "$D/out" 2>&1
check_exit 2 $?
contains "$D/out" "no terminal on stdin"
contains "$D/out" "the pipe takes the terminal away"

# A dry run changes nothing and asks nothing, so it does not need one.
PATH="$D/bin:$SYSBIN" "$INSTALL" --dry-run < /dev/null > "$D/dry" 2>&1
check_exit 0 $?
contains "$D/dry" "Fine for --dry-run; a real run needs one"
contains "$D/dry" "5/5 The product"
absent   "$D/dry" "no terminal on stdin."
assert_no_mutation "$CC_STUB_LOG"
export CC_INSTALL_TEST_TTY=1

# --help must still work with no terminal, or nobody can read it from a pipe.
"$INSTALL" --help < /dev/null > "$D/help" 2>&1
check_exit 0 $?
contains "$D/help" "--source <path|url>"
contains "$D/help" "--no-setup"
contains "$D/help" "Gone in 1.0: --name, --dir and --public-clone"
contains "$D/help" "CC_INSTALL_TEMPLATE"
contains "$D/help" "claude-computer setup"
absent   "$D/help" "private copy of the claude-computer template"

# --------------------------------------------------------------------------
banner "(vi) Linux"
D="$WORK/vi"; mkdir -p "$D/bin"
export CC_STUB_LOG="$D/log"; : > "$CC_STUB_LOG"
stub "$D/bin" uname <<'EOF'
echo Linux
EOF
base_env
unset CC_INSTALL_TEST_UNAME_S          # let the uname stub answer, as a real Linux box would
PATH="$D/bin:$SYSBIN" "$INSTALL" --dry-run --yes > "$D/out" 2>&1
check_exit 3 $?
contains "$D/out" "macOS only"
contains "$D/out" "reached from a Mac over SSH with the fleet pack"
export CC_INSTALL_TEST_UNAME_S=Darwin

# --------------------------------------------------------------------------
banner "(vii) bad arguments, and the flags that are gone"
D="$WORK/vii"; mkdir -p "$D"
export CC_STUB_LOG="$D/log"; : > "$CC_STUB_LOG"
base_env
"$INSTALL" --nonsense > "$D/out" 2>&1
check_exit 2 $?
"$INSTALL" --source > "$D/out" 2>&1
check_exit 2 $?
contains "$D/out" "--source needs a path or a URL"
"$INSTALL" --to > "$D/out" 2>&1
check_exit 2 $?
contains "$D/out" "--to needs a release tag"
"$INSTALL" --to 1.0 --dry-run > "$D/out" 2>&1
check_exit 2 $?
contains "$D/out" "--to wants a release tag like v1.0.0"
"$INSTALL" --source "$D/no-such-folder" --dry-run > "$D/out" 2>&1
check_exit 2 $?
contains "$D/out" "no such folder, and not a URL"
for f in "--name x" "--dir $D/x" "--public-clone"; do
  # shellcheck disable=SC2086  # the flag and its value are meant to split
  "$INSTALL" --dry-run $f > "$D/out" 2>&1
  check_exit 2 $?
  contains "$D/out" "is gone in 1.0"
  contains "$D/out" "claude-computer setup"
done

# --------------------------------------------------------------------------
banner "(viii) --source: a checkout, a URL, --to and --pre in the plan"
D="$WORK/viii"; mkdir -p "$D/bin"
export CC_STUB_LOG="$D/log"; : > "$CC_STUB_LOG"
stub_clt "$D/bin" "$D/dev"
stub_brew "$D/bin" yes
stub_gh "$D/bin" yes
stub_uv "$D/bin"
stub "$D/bin" claude <<'EOF'
exit 0
EOF
base_env
export CC_INSTALL_TEST_BREW_PREFIXES="$D/bin/brew"
export CC_INSTALL_TEST_CLAUDE_NATIVE="$D/no-claude"
export CC_INSTALL_TEST_ZPROFILE="$D/zprofile"
PATH="$D/bin:$SYSBIN" "$INSTALL" --dry-run --yes --source "$PWD" --to v1.0.0-rc.1 --pre > "$D/out" 2>&1
check_exit 0 $?
contains "$D/out" "product: the checkout at $PWD (--source)"
contains "$D/out" "the product: nothing — it is installed from the checkout you named"
contains "$D/out" "Installing the product from the checkout at $PWD"
contains "$D/out" "$PWD/bin/claude-computer install --source $PWD --to v1.0.0-rc.1 --pre"
absent   "$D/out" "git clone"
absent   "$D/out" "git ls-remote"
assert_no_mutation "$CC_STUB_LOG"
PATH="$D/bin:$SYSBIN" "$INSTALL" --dry-run --yes --source https://example.com/cc.git --to v1.2.3 > "$D/out" 2>&1
check_exit 0 $?
contains "$D/out" "https://example.com/cc.git   (the product: its newest release)"
contains "$D/out" "git clone --quiet --depth 1 --branch v1.2.3 https://example.com/cc.git"
absent   "$D/out" "git ls-remote"        # a pinned release needs no lookup
contains "$D/out" "install --source https://example.com/cc.git --to v1.2.3"
absent   "$D/out" "--pre"
CC_INSTALL_TEMPLATE=you/your-fork PATH="$D/bin:$SYSBIN" "$INSTALL" --dry-run --yes > "$D/out" 2>&1
check_exit 0 $?
contains "$D/out" "https://github.com/you/your-fork.git   (the product: its newest release)"
assert_no_mutation "$CC_STUB_LOG"

# --------------------------------------------------------------------------
# A stale developer path: `xcode-select -p` answers, but the directory it names holds no
# real git. install.sh must decide the tools are missing from the filesystem alone and never
# run the shim to find out.
banner "(ix) a stale developer path never touches the shim"
D="$WORK/ix"; mkdir -p "$D/bin" "$D/stale"
export CC_STUB_LOG="$D/log"; : > "$CC_STUB_LOG"
stub "$D/bin" xcode-select <<EOF
case "\$1" in -p) echo "$D/stale"; exit 0 ;; esac
exit 0
EOF
stub "$D/bin" git <<'EOF'
exit 0
EOF
stub "$D/bin" clang <<'EOF'
exit 0
EOF
base_env
export CC_INSTALL_TEST_BREW_PREFIXES="$D/no-brew"
export CC_INSTALL_TEST_CLAUDE_NATIVE="$D/no-claude"
export CC_INSTALL_TEST_ZPROFILE="$D/zprofile"
PATH="$D/bin:$SYSBIN" "$INSTALL" --dry-run < /dev/null > "$D/out" 2>&1
check_exit 0 $?
contains "$D/out" "the path is set but git or clang is broken"
contains "$D/out" "git identity — checked once the Command Line Tools are in"
assert_no_shim_invoked "$CC_STUB_LOG"
assert_no_mutation "$CC_STUB_LOG"

# --------------------------------------------------------------------------
banner "(x) a dry run leaves ~/.zshrc as it was, and says what it would add"
D="$WORK/x"; mkdir -p "$D/bin"
export CC_STUB_LOG="$D/log"; : > "$CC_STUB_LOG"
stub_clt "$D/bin" "$D/dev"
stub_brew "$D/bin" yes
stub_gh "$D/bin" yes
stub_uv "$D/bin"
stub "$D/bin" claude <<'EOF'
exit 0
EOF
base_env
export CC_INSTALL_TEST_BREW_PREFIXES="$D/bin/brew"
export CC_INSTALL_TEST_CLAUDE_NATIVE="$D/no-claude"
export CC_INSTALL_TEST_ZPROFILE="$D/zprofile"
printf 'alias gs="git status"\n' > "$HOME/.zshrc"
PATH="$D/bin:$SYSBIN" "$INSTALL" --dry-run --yes > "$D/out" 2>&1
check_exit 0 $?
contains "$D/out" "one marked block in ~/.zshrc"
contains "$D/out" "# >>> claude-computer >>>"
contains "$D/out" "# <<< claude-computer <<<"
contains "$D/out" 'export CC_HOME="${CC_HOME:-$HOME/claude-computer}"'
contains "$D/out" "Nothing else in the file is touched"
is_same="$(cat "$HOME/.zshrc")"
if [ "$is_same" = 'alias gs="git status"' ]; then ok "~/.zshrc is unchanged"; else bad "~/.zshrc changed in a dry run"; fi

# --------------------------------------------------------------------------
banner "(xi) a ~/.zshrc that is a link is named and left alone"
D="$WORK/xi"; mkdir -p "$D/bin"
export CC_STUB_LOG="$D/log"; : > "$CC_STUB_LOG"
stub_clt "$D/bin" "$D/dev"
stub_brew "$D/bin" yes
stub_gh "$D/bin" yes
stub_uv "$D/bin"
stub "$D/bin" claude <<'EOF'
exit 0
EOF
base_env
export CC_INSTALL_TEST_BREW_PREFIXES="$D/bin/brew"
export CC_INSTALL_TEST_CLAUDE_NATIVE="$D/no-claude"
export CC_INSTALL_TEST_ZPROFILE="$D/zprofile"
printf '# dotfiles\n' > "$D/dotfiles-zshrc"
ln -s "$D/dotfiles-zshrc" "$HOME/.zshrc"
PATH="$D/bin:$SYSBIN" "$INSTALL" --dry-run --yes > "$D/out" 2>&1
check_exit 0 $?
contains "$D/out" "is a link (your dotfiles) — left alone"
contains "$D/out" "is a link (your dotfiles, from setup): not touching it"
absent   "$D/out" "# >>> claude-computer >>>"

# --------------------------------------------------------------------------
banner "(xii) it asks no question and creates no repo"
D="$WORK/xii"; mkdir -p "$D/bin"
export CC_STUB_LOG="$D/log"; : > "$CC_STUB_LOG"
stub_clt "$D/bin" "$D/dev"
stub_brew "$D/bin" yes
stub_gh "$D/bin" yes
stub_uv "$D/bin"
stub "$D/bin" claude <<'EOF'
exit 0
EOF
base_env
export CC_INSTALL_TEST_BREW_PREFIXES="$D/bin/brew"
export CC_INSTALL_TEST_CLAUDE_NATIVE="$D/no-claude"
export CC_INSTALL_TEST_ZPROFILE="$D/zprofile"
# With a terminal and no flags, the old installer asked for a repo name. The answer below
# would be consumed as one; the new installer reads nothing, so it must still be unread.
printf 'sys-admin\n' | PATH="$D/bin:$SYSBIN" "$INSTALL" --dry-run > "$D/out" 2>&1
check_exit 0 $?
absent   "$D/out" "Repo name"
absent   "$D/out" "What should your private repo be called"
absent   "$D/out" "sys-admin"
absent   "$D/out" "gh repo create"
absent   "$D/out" "gh repo clone"
if grep -q '^gh repo' "$CC_STUB_LOG"; then bad "the installer ran a gh repo command"; else ok "no gh repo command"; fi

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
