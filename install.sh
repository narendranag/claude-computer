#!/usr/bin/env bash
# install.sh — put the operator on a new Mac: its tools, then the product, then hand it the machine.
#
# This is the one-liner behind https://claude-computer.com/install.sh. It does by hand what
# the README's commands do, checking what is already there and skipping it. It is safe to
# re-run: every step is idempotent and every step announces itself before it acts.
#
# It cannot read its own source (it is usually piped in from curl), so the --help text lives
# in usage() below rather than in this comment block. Keep the two in step.
#
# What it never does: read, write or ask for a credential; run sudo itself; download anything
# but the official Homebrew installer, the product from GitHub, and whatever brew and gh
# fetch; phone home. It edits no shell profile but one `brew shellenv` line in ~/.zprofile and
# one marked block in ~/.zshrc, and it replaces no file of yours. The product's own installer
# (`claude-computer install`) builds ~/.claude/settings.json and adds Claude's plugin.
#
# Exit codes: 0 ok · 1 a step failed · 2 usage, or no terminal · 3 not macOS · 5 the Command
# Line Tools installer never finished · 75 the product's repository could not be reached: try
# later. (4 and 6 were the old repo-and-folder checks; the instance is setup's job now.)
set -euo pipefail

VERSION="0.9.0"
TEMPLATE="${CC_INSTALL_TEMPLATE:-narendranag/claude-computer}"
BREW_INSTALLER_URL="https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh"

usage() {
  cat <<'EOF'
install.sh — put the operator on a new Mac: Xcode Command Line Tools, Homebrew, the GitHub
CLI, Claude Code, and the claude-computer product itself. Then it hands over to
`claude-computer setup`, which makes your instance.

Usage:
  /bin/bash -c "$(curl -fsSL https://claude-computer.com/install.sh)"
  /bin/bash -c "$(curl -fsSL https://claude-computer.com/install.sh)" -- --dry-run

  The `--` matters. In `bash -c <script> <name> <args…>` the first word after the script
  becomes $0, so flags need a placeholder in front of them. Run from a local checkout it is
  just `./install.sh --dry-run`.

It asks no question of its own. It installs the product under ~/.local/share/claude-computer
(one read-only folder per release, never edited), puts one marked block in ~/.zshrc so its
tools are on your PATH, and runs `claude-computer setup`.

Flags:
  --dry-run        print every command it would run; change nothing on the machine
  --yes            do not pause for confirmation
  --source <path|url>
                   install the product from a local checkout (development and CI) or another
                   URL, instead of https://github.com/<template>.git. A checkout needs a
                   release tag: pass --to, and --pre for a prerelease
  --to <tag>       install this release instead of the newest (vMAJOR.MINOR.PATCH)
  --pre            let prereleases count when choosing the newest
  --no-setup       install the product, then stop: run `claude-computer setup` yourself
  --help           this text
  --version        print the version and exit

Gone in 1.0: --name, --dir and --public-clone. Your instance (its folder, ~/claude-computer,
and its private repo) is made by `claude-computer setup`, which asks for what it needs; the
installer no longer creates a GitHub repo or clones anything into your home.

Environment:
  CC_INSTALL_TEMPLATE   repo slug the product comes from (default: this template's own repository).
                        Set it if you are installing from a fork.
  CC_DATA               where the product lives (default: ~/.local/share/claude-computer)
  CC_HOME               where your instance lives (default: ~/claude-computer); the .zshrc
                        block exports it
  NO_COLOR              set to anything to turn colour off.

A real run needs a terminal on stdin, which is why the command above is
`bash -c "$(curl …)"` and not `curl … | bash`: the Homebrew installer's sudo prompt, `gh auth
login` and `claude-computer setup` all read from the terminal, and a pipe takes it away.
`--help` and `--version` change nothing and ask nothing; `--dry-run` changes nothing either,
and works down a pipe.

Exit codes: 0 ok · 1 a step failed · 2 usage, or a real run with no terminal · 3 not macOS ·
5 the Command Line Tools installer never finished · 75 the product's repository could not be
reached: try later.
EOF
}

# ---------------------------------------------------------------------------
# Test-only overrides. These exist so tests/install-dry-run.sh and tests/install-product.sh
# can simulate a machine without weakening any real check: unset (the default on a real Mac)
# every probe below behaves exactly as written. Do not set them by hand.
#   CC_INSTALL_TEST_TTY             1 = pretend stdin is a terminal
#   CC_INSTALL_TEST_UNAME_S         value of `uname -s`
#   CC_INSTALL_TEST_ARCH            value of `uname -m`
#   CC_INSTALL_TEST_OS_VERSION      value of `sw_vers -productVersion`
#   CC_INSTALL_TEST_BREW_PREFIXES   colon-separated brew paths to probe
#   CC_INSTALL_TEST_CLAUDE_NATIVE   colon-separated native-install paths to probe
#   CC_INSTALL_TEST_ZPROFILE        path to use instead of ~/.zprofile
#   CC_INSTALL_TEST_ADMIN           yes | no
#   CC_INSTALL_TEST_DISK_KB         free KB to report instead of asking df
#   CC_INSTALL_TEST_SKIP_NET        1 = skip the reachability probe
#   CC_INSTALL_TEST_ONLY_PRODUCT    1 = run only phase 5 (the product), the ~/.zshrc block and
#                                   the handover: no preflight, no Command Line Tools, Homebrew,
#                                   gh or Claude Code. For a throwaway HOME; never on a real Mac
#   CC_INSTALL_TEST_SETUP_BIN       a program to run as `<it> setup` instead of
#                                   claude-computer's own setup
# ---------------------------------------------------------------------------

# ---- output ---------------------------------------------------------------
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  C_B=$'\033[1m'; C_G=$'\033[32m'; C_Y=$'\033[33m'; C_R=$'\033[31m'; C_D=$'\033[2m'; C_0=$'\033[0m'
else
  C_B=""; C_G=""; C_Y=""; C_R=""; C_D=""; C_0=""
fi

say()  { printf '%s\n' "$*"; }
info() { printf '%s%s%s\n' "$C_D" "$*" "$C_0"; }
warn() { printf '%s! %s%s\n' "$C_Y" "$*" "$C_0" >&2; }
err()  { printf '%sinstall.sh: %s%s\n' "$C_R" "$*" "$C_0" >&2; }
die()  { code="$1"; shift; err "$*"; exit "$code"; }
head2() { printf '\n%s%s%s\n' "$C_B" "$*" "$C_0"; }

have()      { printf '  %s✓%s %s\n' "$C_G" "$C_0" "$*"; }
will()      { printf '  %s→%s %s\n' "$C_B" "$C_0" "$*"; }
needs_you() { printf '  %s!%s %s\n' "$C_Y" "$C_0" "$*"; }

# ---- flags ----------------------------------------------------------------
DRY=0
ASSUME_YES=0
SOURCE=""
TO=""
PRE=0
NO_SETUP=0

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run)      DRY=1; shift ;;
    --yes|-y)       ASSUME_YES=1; shift ;;
    --source)       [ $# -ge 2 ] || die 2 "--source needs a path or a URL"; SOURCE="$2"; shift 2 ;;
    --to)           [ $# -ge 2 ] || die 2 "--to needs a release tag"; TO="$2"; shift 2 ;;
    --pre)          PRE=1; shift ;;
    --no-setup)     NO_SETUP=1; shift ;;
    --name|--dir|--public-clone)
      die 2 "$1 is gone in 1.0: the product installs under ~/.local/share/claude-computer, and \`claude-computer setup\` makes your instance, its folder and its private repo. Run it with no such flag." ;;
    -h|--help)      usage; exit 0 ;;
    --version)      say "install.sh $VERSION"; exit 0 ;;
    --)             shift ;;
    *)              usage >&2; die 2 "unknown argument: $1" ;;
  esac
done

case "$TO" in
  "") ;;
  v[0-9]*.[0-9]*.[0-9]*) ;;
  *) die 2 "--to wants a release tag like v1.0.0, not '$TO'" ;;
esac

# Where things go. CC_DATA and CC_HOME are the same variables bin/claude-computer reads, with
# the same defaults; the installer only has to agree with it.
DATA="${CC_DATA:-${XDG_DATA_HOME:-$HOME/.local/share}/claude-computer}"
INSTANCE="${CC_HOME:-$HOME/claude-computer}"
PRODUCT_URL="https://github.com/$TEMPLATE.git"

tilde() { case "$1" in "$HOME"/*) printf '~%s' "${1#"$HOME"}" ;; *) printf '%s' "$1" ;; esac; }

# --source: an existing folder is a checkout; anything else must look like a URL.
SOURCE_KIND="default"
if [ -n "$SOURCE" ]; then
  if [ -d "$SOURCE" ]; then
    SOURCE="$(cd "$SOURCE" && pwd -P)"
    SOURCE_KIND="checkout"
  else
    case "$SOURCE" in
      *://*|*@*:*) SOURCE_KIND="url" ;;
      *) die 2 "--source: no such folder, and not a URL: $SOURCE" ;;
    esac
  fi
fi


# ---- traps ----------------------------------------------------------------
STEP="starting up"

# shellcheck disable=SC2317,SC2329  # invoked by the ERR trap below, not by name (older shellcheck: SC2317)
on_err() {
  err "failed during: $STEP"
  err "nothing is half-installed that a re-run cannot finish — run the same command again."
}
trap on_err ERR

# ---- the run idiom --------------------------------------------------------
# Same shape as setup-tools.sh: in --dry-run every command is printed and none is run.
# For the handful of things that are a shell line, not an argv: print it in dry-run,
# and let the caller run the real thing in its own branch.
show() { printf '    %s%s%s\n' "$C_D" "$*" "$C_0"; }

run() {
  if [ "$DRY" -eq 1 ]; then
    printf '    %s%s%s\n' "$C_D" "$*" "$C_0"
  else
    "$@"
  fi
}

confirm() {
  local reply
  if [ "$DRY" -eq 1 ] || [ "$ASSUME_YES" -eq 1 ]; then return 0; fi
  printf '%s [y/N] ' "$1"
  read -r reply || reply=""
  case "$reply" in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

is_tty() {
  if [ "${CC_INSTALL_TEST_TTY:-0}" = "1" ]; then return 0; fi
  [ -t 0 ]
}

# ---- terminal gate --------------------------------------------------------
# `curl … | bash` puts the download on stdin. The Homebrew installer's sudo prompt and
# `gh auth login` both need the terminal there instead, so refuse rather than hang.
#
# A dry run changes nothing and asks nothing, so it has no use for a terminal: let it
# through, including down a pipe, and say once that the real thing needs one.
if ! is_tty; then
  if [ "$DRY" -eq 1 ]; then
    say "(No terminal on stdin. Fine for --dry-run; a real run needs one — see --help.)"
  else
    err "no terminal on stdin."
    say "Run it this way instead, so the installers can ask you for a password:"
    say ""
    say "  /bin/bash -c \"\$(curl -fsSL https://claude-computer.com/install.sh)\""
    say ""
    say "Not: curl … | bash — the pipe takes the terminal away."
    exit 2
  fi
fi

# ---- probes ---------------------------------------------------------------
uname_s() { printf '%s' "${CC_INSTALL_TEST_UNAME_S:-$(uname -s)}"; }
uname_m() { printf '%s' "${CC_INSTALL_TEST_ARCH:-$(uname -m)}"; }

os_version() {
  if [ -n "${CC_INSTALL_TEST_OS_VERSION:-}" ]; then
    printf '%s' "$CC_INSTALL_TEST_OS_VERSION"
  elif command -v sw_vers >/dev/null 2>&1; then
    sw_vers -productVersion 2>/dev/null || printf 'unknown'
  else
    printf 'unknown'
  fi
}

ZPROFILE="${CC_INSTALL_TEST_ZPROFILE:-$HOME/.zprofile}"
BREW_PREFIXES="${CC_INSTALL_TEST_BREW_PREFIXES:-/opt/homebrew/bin/brew:/usr/local/bin/brew}"
CLAUDE_NATIVE="${CC_INSTALL_TEST_CLAUDE_NATIVE:-$HOME/.local/bin/claude:$HOME/.claude/local}"

# Homebrew is regularly installed but not yet on PATH — that is the single most common
# stall for a new user — so probe the two prefixes by path, not just `command -v`.
find_brew() {
  local saved_ifs p
  saved_ifs="$IFS"; IFS=":"
  for p in $BREW_PREFIXES; do
    IFS="$saved_ifs"
    if [ -x "$p" ]; then printf '%s' "$p"; return 0; fi
    IFS=":"
  done
  IFS="$saved_ifs"
  command -v brew 2>/dev/null || return 1
}

# /usr/bin/git, /usr/bin/clang and /usr/bin/python3 are not those programs on a Mac without
# the Command Line Tools: they are one small shim binary, and *invoking* any of them pops the
# "install developer tools" GUI dialog. Nothing may execute one before step 1 has finished —
# not even under --dry-run, which promises to change nothing and ask nothing.
#
# So this probe is filesystem-first. A stale developer directory after an OS upgrade leaves
# `xcode-select -p` answering while the tools underneath are gone, which is the case the
# three-way check exists for; looking for the real binaries on disk catches it without
# running the shim. Only once they are there is it safe to execute git and clang, because by
# then /usr/bin/git forwards to a real one instead of opening the installer.
clt_ok() {
  local p
  p="$(xcode-select -p 2>/dev/null)" || return 1
  [ -n "$p" ] || return 1
  [ -d "$p" ] || return 1
  [ -x "$p/usr/bin/git" ] || return 1
  [ -x "$p/usr/bin/clang" ] || return 1
  git --version >/dev/null 2>&1 || return 1
  clang --version >/dev/null 2>&1 || return 1
  return 0
}

find_claude_native() {
  local saved_ifs p
  saved_ifs="$IFS"; IFS=":"
  for p in $CLAUDE_NATIVE; do
    IFS="$saved_ifs"
    if [ -e "$p" ]; then printf '%s' "$p"; return 0; fi
    IFS=":"
  done
  IFS="$saved_ifs"
  return 1
}

is_admin() {
  if [ -n "${CC_INSTALL_TEST_ADMIN:-}" ]; then
    [ "$CC_INSTALL_TEST_ADMIN" = "yes" ]
    return
  fi
  id -Gn 2>/dev/null | tr ' ' '\n' | grep -qx admin
}

free_kb() {
  if [ -n "${CC_INSTALL_TEST_DISK_KB:-}" ]; then
    printf '%s' "$CC_INSTALL_TEST_DISK_KB"
  else
    df -k "$HOME" 2>/dev/null | awk 'NR==2 {print $4}' || printf '0'
  fi
}

net_ok() {
  if [ "${CC_INSTALL_TEST_SKIP_NET:-0}" = "1" ]; then return 0; fi
  curl -fsS --max-time 10 -o /dev/null "https://github.com" 2>/dev/null
}

# ---- the product ----------------------------------------------------------
# Phase 5. The product is installed by its own command, `claude-computer install`, which
# mirrors the repository under $DATA, checks the newest release out read-only, links the
# tools and builds ~/.claude/settings.json. This script only has to get that command onto the
# machine: from a checkout (--source <path>), or from the release it is about to install.
DO_UV=0
BREW_BIN=""
ZSHRC="$HOME/.zshrc"
BLOCK_BEGIN="# >>> claude-computer >>>"
BLOCK_END="# <<< claude-computer <<<"

# The release tags of a repository, lowest first: vMAJOR.MINOR.PATCH, optionally -prerelease.
release_tags() {
  git ls-remote --tags --refs "$1" 2>/dev/null |
    sed -n 's|.*refs/tags/||p' |
    grep -E '^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$' |
    sort -t. -k1.2,1n -k2,2n -k3,3n || true
}

# The newest release to take the installer from: the highest stable tag, or the highest of all
# with --pre or when the repository has no stable tag yet (the rule claude-computer applies).
newest_release() {
  local all stable
  all="$(release_tags "$1")"
  stable="$(printf '%s\n' "$all" | grep -v -- '-' || true)"
  if [ -n "$stable" ] && [ "$PRE" -eq 0 ]; then
    printf '%s\n' "$stable" | tail -n 1
  else
    printf '%s\n' "$all" | tail -n 1
  fi
}

# The ~/.zshrc block. $HOME stays a variable in it, so the file survives a rename of the home
# folder. The two PATH entries are added only when they are not there already, which is what
# lets dotfiles/zshrc (linked by setup, replacing ~/.zshrc) carry the same lines without a
# second copy of either entry when both are present.
block_text() {
  local data_default="$DATA"
  case "$DATA" in "$HOME"/*) data_default="\$HOME${DATA#"$HOME"}" ;; esac
  cat <<EOF
$BLOCK_BEGIN
# Added by the claude-computer installer; it rewrites only what is between these two lines.
export CC_HOME="\${CC_HOME:-\$HOME/claude-computer}"
for _cc_dir in "\${CC_DATA:-$data_default}/bin" "\$CC_HOME/bin"; do
  case ":\$PATH:" in
    *":\$_cc_dir:"*) ;;
    *) [ -d "\$_cc_dir" ] && PATH="\$_cc_dir:\$PATH" ;;
  esac
done
unset _cc_dir
export PATH
$BLOCK_END
EOF
}

# Add the block, or bring an existing one up to date. Idempotent; never replaces the file.
add_shell_block() {
  local blk tmp
  if [ -L "$ZSHRC" ]; then
    info "  $ZSHRC is a link (your dotfiles, from setup): not touching it — they set the same PATH"
    return 0
  fi
  if [ "$DRY" -eq 1 ]; then
    say "  Adding one marked block to $(tilde "$ZSHRC") — your own lines are not touched, and a block that is there is rewritten in place:"
    block_text | while IFS= read -r line; do show "$line"; done
    return 0
  fi
  blk="$(mktemp "${TMPDIR:-/tmp}/cc-zshrc-block.XXXXXX")"
  block_text > "$blk"
  if [ -f "$ZSHRC" ] && grep -qxF "$BLOCK_BEGIN" "$ZSHRC"; then
    if ! grep -qxF "$BLOCK_END" "$ZSHRC"; then
      warn "$ZSHRC has the opening line of the claude-computer block but not the closing one: left alone. Fix it by hand, then run this again."
      rm -f "$blk"
      return 0
    fi
    tmp="$(mktemp "${TMPDIR:-/tmp}/cc-zshrc.XXXXXX")"
    awk -v b="$BLOCK_BEGIN" -v e="$BLOCK_END" -v blk="$blk" '
      $0 == b { while ((getline l < blk) > 0) print l; skip = 1; next }
      skip && $0 == e { skip = 0; next }
      !skip { print }
    ' "$ZSHRC" > "$tmp"
    if [ "$(cat "$tmp")" = "$(cat "$ZSHRC")" ]; then
      info "  $(tilde "$ZSHRC") already has the block, up to date"
    else
      cat "$tmp" > "$ZSHRC"
      say "  Updated the claude-computer block in $(tilde "$ZSHRC")"
    fi
    rm -f "$tmp"
  else
    if [ -s "$ZSHRC" ]; then printf '\n' >> "$ZSHRC"; fi
    cat "$blk" >> "$ZSHRC"
    say "  Added the claude-computer block to $(tilde "$ZSHRC"): ~/claude-computer/bin, then $(tilde "$DATA")/bin, on your PATH, and CC_HOME."
  fi
  rm -f "$blk"
}

install_product() {
  local boot="" tmpdir="" tag="$TO" src rc=0
  local -a args
  STEP="the product"

  # uv runs bin/claude-computer (its shebang). Nothing else here needs it.
  if [ "$DO_UV" -eq 1 ]; then
    say "  Installing uv, which runs claude-computer. No password needed."
    run "$BREW_BIN" install uv
  fi

  case "$SOURCE_KIND" in
    checkout)
      boot="$SOURCE"
      src="$SOURCE"
      say "  Installing the product from the checkout at $SOURCE (--source)."
      [ -x "$boot/bin/claude-computer" ] || die 1 "$SOURCE has no executable bin/claude-computer — it is not a claude-computer checkout"
      ;;
    *)
      src="${SOURCE:-$PRODUCT_URL}"
      say "  Fetching the installer from $src — the release it is about to install."
      if [ "$DRY" -eq 1 ]; then
        if [ -z "$tag" ]; then
          show "git ls-remote --tags --refs $src      # → the newest release tag"
          tag="<newest release>"
        fi
        tmpdir="<a temporary folder>"
        show "git clone --quiet --depth 1 --branch $tag $src $tmpdir/product"
      else
        if [ -z "$tag" ]; then
          tag="$(newest_release "$src")"
          if [ -z "$tag" ]; then
            err "could not read the releases of $src — no network, or it has no release tag (vMAJOR.MINOR.PATCH)."
            say "Nothing was changed by this step. Try again in a minute."
            exit 75
          fi
        fi
        say "  Release: $tag"
        tmpdir="$(mktemp -d "${TMPDIR:-/tmp}/cc-install.XXXXXX")"
        if ! git clone --quiet --depth 1 --branch "$tag" "$src" "$tmpdir/product" >/dev/null 2>&1; then
          rm -rf "$tmpdir"
          err "could not fetch $tag from $src."
          say "Nothing was changed by this step. Try again in a minute."
          exit 75
        fi
      fi
      boot="$tmpdir/product"
      ;;
  esac

  args=(install --source "$src")
  # With a fetched release, that release is what gets installed; --to only pins another one.
  [ -z "$TO" ] || args+=(--to "$TO")
  [ "$PRE" -eq 0 ] || args+=(--pre)

  say "  claude-computer install mirrors the repository, checks the release out read-only under"
  say "  $(tilde "$DATA"), links its tools, builds ~/.claude/settings.json and adds Claude's plugin."
  if [ "$DRY" -eq 1 ]; then
    show "$boot/bin/claude-computer ${args[*]}"
    [ -z "$tmpdir" ] || show "rm -rf $tmpdir"
  else
    "$boot/bin/claude-computer" "${args[@]}" || rc=$?
    [ -z "$tmpdir" ] || rm -rf "$tmpdir"
    case "$rc" in
      0) ;;
      75) err "claude-computer install could not reach the repository."; say "Try again in a minute: nothing is half-installed that a re-run cannot finish."; exit 75 ;;
      *) die 1 "claude-computer install stopped (exit $rc) — its output above says why. Re-running this is safe." ;;
    esac
    [ -f "$DATA/bin/claude-computer" ] || die 1 "claude-computer install finished but $(tilde "$DATA")/bin/claude-computer is not there"
    say "  ${C_G}✓${C_0} the product is installed ($(tilde "$DATA")/bin has its tools)"
  fi

  STEP="your PATH"
  add_shell_block
}

# The handover: setup makes the instance. Its exit 2 is a stub in a release that has no setup
# yet, or a question it could not ask: either way, not a failed install.
handover() {
  local setup rc=0
  STEP="the handover"
  setup="${CC_INSTALL_TEST_SETUP_BIN:-$DATA/bin/claude-computer}"

  head2 "Done. The product is installed; setup makes it yours."

  if [ "$DRY" -eq 1 ]; then
    show "$(tilde "$DATA")/bin/claude-computer setup"
    return 0
  fi
  # This process's own PATH, so what setup starts finds the tools without a new shell.
  PATH="$INSTANCE/bin:$DATA/bin:$PATH"
  export PATH

  if [ "$NO_SETUP" -eq 1 ] || ! is_tty; then
    say "  Next: open a new terminal window, then run ${C_B}claude-computer setup${C_0}."
    return 0
  fi

  say "  Next is ${C_B}claude-computer setup${C_0}: it names this Mac and makes your instance, ${C_B}$(tilde "$INSTANCE")${C_0}."
  say "  It asks for what it needs. Every login and every password stays yours."
  say ""
  "$setup" setup || rc=$?
  say ""
  case "$rc" in
    0)
      say "  ${C_G}✓${C_0} setup is done."
      say "  Open a new terminal window (or run ${C_B}exec zsh -l${C_0}), then ${C_B}cd $(tilde "$INSTANCE") && claude${C_0}."
      say "  Log in to Claude Code and check the status line reads ${C_B}⏵⏵ auto mode on${C_0};"
      say "  Shift+Tab cycles the modes. Never ${C_B}bypass permissions${C_0}."
      ;;
    2)
      say "  This release's ${C_B}claude-computer setup${C_0} is not ready yet (it exited 2: no setup in it, or a"
      say "  question it could not ask). The product is installed either way. Next:"
      say "    open a new terminal window, then run ${C_B}claude-computer setup${C_0}"
      say "    — or, once this release has it, ${C_B}claude-computer update${C_0} first."
      ;;
    *)
      warn "claude-computer setup stopped (exit $rc); its output above says why."
      say "  The product is installed and setup is safe to run again: ${C_B}claude-computer setup${C_0}"
      trap - ERR
      exit 1
      ;;
  esac
  info "  This script does not start Claude Code for you, and sets no permission mode. You do."
}

# The test seam: phase 5, the ~/.zshrc block and the handover, and nothing else. See the list
# of CC_INSTALL_TEST_* variables above.
if [ "${CC_INSTALL_TEST_ONLY_PRODUCT:-0}" = "1" ]; then

  head2 "5/5 The product"
  install_product
  handover
  trap - ERR
  exit 0
fi

# ---- preflight ------------------------------------------------------------
STEP="preflight"

say ""
say "${C_B}claude-computer installer${C_0} ${C_D}$VERSION${C_0}"
if [ "$DRY" -eq 1 ]; then say "${C_Y}dry run — nothing on this machine will change.${C_0}"; fi


case "$SOURCE_KIND" in
  checkout) say "${C_D}product: the checkout at $SOURCE (--source)${C_0}" ;;
  url)      say "${C_D}product: $SOURCE (--source)${C_0}" ;;
  *)        say "${C_D}product: $TEMPLATE${C_0}" ;;
esac
say "${C_D}installs to: $(tilde "$DATA") · your instance (made by setup): $(tilde "$INSTANCE")${C_0}"

head2 "The machine"

if [ "$(uname_s)" != "Darwin" ]; then
  err "this installer is macOS only (found $(uname_s))."
  say "Other machines, Linux ones included, are reached from a Mac over SSH with the fleet pack; they are never set up this way."
  say "See the README: https://github.com/$TEMPLATE#what-this-assumes"
  exit 3
fi
have "macOS $(os_version)"

ARCH="$(uname_m)"
case "$ARCH" in
  arm64)  have "Apple silicon ($ARCH)" ;;
  x86_64) have "Intel ($ARCH) — note: the MacParakeet dictation and transcript pipeline is Apple silicon only; the Brewfile skips it here" ;;
  *)      warn "unrecognised architecture: $ARCH — Homebrew may not support it" ;;
esac

if is_admin; then
  have "you are an administrator (Homebrew needs it)"
else
  needs_you "you are not an administrator — the Homebrew install will fail; log in as one first"
fi

FREE="$(free_kb)"
case "$FREE" in
  ''|*[!0-9]*) warn "could not read free disk space" ;;
  *)
    FREE_GB=$((FREE / 1024 / 1024))
    if [ "$FREE_GB" -lt 15 ]; then
      needs_you "${FREE_GB}GB free — the Command Line Tools and Homebrew want about 15GB"
    else
      have "${FREE_GB}GB free on this volume"
    fi
    ;;
esac

if net_ok; then
  have "github.com is reachable"
else
  needs_you "could not reach github.com — check your connection before continuing"
fi


head2 "What it will fetch"
say "  $BREW_INSTALLER_URL   ${C_D}(the official Homebrew installer)${C_0}"
case "$SOURCE_KIND" in
  checkout) say "  ${C_D}the product: nothing — it is installed from the checkout you named${C_0}" ;;
  url)      say "  $SOURCE   ${C_D}(the product: its newest release)${C_0}" ;;
  *)        say "  $PRODUCT_URL   ${C_D}(the product: its newest release)${C_0}" ;;
esac
say "  ${C_D}whatever brew and gh download for gh, uv and the Claude Code cask${C_0}"

head2 "What is already here"
DO_CLT=0
if clt_ok; then
  have "Xcode Command Line Tools ($(xcode-select -p 2>/dev/null))"
else
  DO_CLT=1
  if xcode-select -p >/dev/null 2>&1; then
    will "Xcode Command Line Tools — the path is set but git or clang is broken (stale after an OS upgrade); reinstalling"
  else
    will "Xcode Command Line Tools — a GUI dialog will open; click Install"
  fi
fi

DO_BREW=0
BREW_BIN=""
# Whether the shell that started this script has brew on its PATH. This script puts brew on its
# own PATH, but cannot change its parent's: without it, `claude` is not found there afterwards.
BREW_IN_SHELL=0
command -v brew >/dev/null 2>&1 && BREW_IN_SHELL=1
if BREW_BIN="$(find_brew)"; then
  if [ "$BREW_IN_SHELL" -eq 1 ]; then
    have "Homebrew ($BREW_BIN)"
  else
    have "Homebrew ($BREW_BIN) — installed but not on your PATH; this run will fix that"
  fi
else
  DO_BREW=1
  BREW_BIN=""
  will "Homebrew — its installer will ask for your password"
fi

DO_GH=0
DO_GH_AUTH=0
GH_ACCOUNT=""
if command -v gh >/dev/null 2>&1; then
  have "gh ($(command -v gh))"
  if gh auth status >/dev/null 2>&1; then
    GH_ACCOUNT="$(gh api user --jq .login 2>/dev/null || true)"
    if [ -n "$GH_ACCOUNT" ]; then
      have "gh is logged in as $GH_ACCOUNT"
    else
      have "gh is logged in"
    fi
  else
    DO_GH_AUTH=1
    needs_you "gh is not logged in — you will do the login yourself"
  fi
else
  DO_GH=1
  DO_GH_AUTH=1
  will "gh (brew install gh)"
  needs_you "then a GitHub login, which you do yourself"
fi

DO_CLAUDE=0
if command -v claude >/dev/null 2>&1; then
  have "Claude Code ($(command -v claude))"
elif CLAUDE_AT="$(find_claude_native)"; then
  have "Claude Code, native install ($CLAUDE_AT) — leaving it alone, not adding a second copy"
elif [ -n "$BREW_BIN" ] && "$BREW_BIN" list --cask claude-code >/dev/null 2>&1; then
  have "Claude Code (the claude-code cask)"
else
  DO_CLAUDE=1
  will "Claude Code (brew install --cask claude-code)"
fi

if command -v uv >/dev/null 2>&1; then
  have "uv ($(command -v uv))"
else
  DO_UV=1
  will "uv (brew install uv) — claude-computer runs on it"
fi

# Reading the git identity means running git, which before step 1 is the shim. A warning
# either way: setup asks for these, and nothing before then makes a commit.
report_git_identity() {
  local n e
  if ! clt_ok; then
    needs_you "git identity — checked once the Command Line Tools are in; setup asks for it either way"
    return 0
  fi
  n="$(git config --global user.name 2>/dev/null || true)"
  e="$(git config --global user.email 2>/dev/null || true)"
  if [ -n "$n" ] && [ -n "$e" ]; then
    have "git identity: $n <$e>"
  else
    needs_you "git has no global user.name/user.email — setup will ask you for them later"
  fi
}
report_git_identity


head2 "The product"
if [ -L "$DATA/current" ]; then
  have "claude-computer is already installed ($(tilde "$DATA"), release $(basename "$(readlink "$DATA/current")")) — this run repairs the wiring; \`claude-computer update\` is what moves to another release"
else
  will "claude-computer, the product: one read-only folder per release under $(tilde "$DATA"), never edited by you or by an update"
fi
if [ -f "$ZSHRC" ] && grep -qxF "$BLOCK_BEGIN" "$ZSHRC" 2>/dev/null; then
  have "the claude-computer block in $(tilde "$ZSHRC") — brought up to date, nothing else in the file touched"
elif [ -L "$ZSHRC" ]; then
  have "$(tilde "$ZSHRC") is a link (your dotfiles) — left alone"
else
  will "one marked block in $(tilde "$ZSHRC"): $(tilde "$INSTANCE")/bin, then $(tilde "$DATA")/bin, on your PATH, and CC_HOME. Nothing else in the file is touched"
fi
will "\`claude-computer install\` also builds ~/.claude/settings.json and adds Claude's plugin (it refuses, and says how to adopt, if you have edits in that file)"
if [ -e "$INSTANCE" ]; then
  have "$(tilde "$INSTANCE") is already there — \`claude-computer setup\` checks it and never overwrites it"
else
  will "then \`claude-computer setup\`, which makes your instance at $(tilde "$INSTANCE") — it asks for what it needs"
fi

head2 "What stays yours"
say "  Every login and every password. This script never reads, writes or asks for a credential."
say "  It never runs sudo itself — Homebrew's own installer does that, and shows you what it will do."
say "  Outside the tools it installs, it touches three things of yours: one ${C_D}brew shellenv${C_0} line in ~/.zprofile,"
say "  one marked block in ~/.zshrc, and (through ${C_D}claude-computer install${C_0}) ~/.claude/settings.json and"
say "  Claude's plugin. It replaces no file, and creates no GitHub repo: setup does, and asks first."

say ""
if [ "$DRY" -eq 1 ]; then
  say "${C_Y}Dry run: here is every command it would run.${C_0}"
elif [ "$ASSUME_YES" -eq 0 ]; then
  if ! confirm "Proceed?"; then
    say "Nothing changed."
    exit 0
  fi
fi

# ---- a. Xcode Command Line Tools -----------------------------------------
STEP="Xcode Command Line Tools"
head2 "1/5 Xcode Command Line Tools"

if [ "$DO_CLT" -eq 0 ]; then
  info "  already installed"
else
  say "  A macOS dialog will open. Click ${C_B}Install${C_0} and accept the licence."
  if [ "$DRY" -eq 1 ]; then
    run xcode-select --install
    info "    (then poll xcode-select -p / git --version for up to 30 minutes)"
  else
    # `xcode-select --install` exits non-zero with "already installed" when it is; that is
    # not a failure, and the poll below is the real answer either way.
    if ! out="$(xcode-select --install 2>&1)"; then
      case "$out" in
        *"already installed"*) info "  the tools are already installed" ;;
        *) info "  $out" ;;
      esac
    fi
    say "  Waiting for the Command Line Tools installer to finish…"
    waited=0
    while [ "$waited" -lt 1800 ]; do
      if clt_ok; then break; fi
      sleep 10
      waited=$((waited + 10))
      if [ $((waited % 120)) -eq 0 ]; then
        info "  still waiting… (${waited}s; the dialog may be behind another window)"
      fi
    done
    if ! clt_ok; then
      err "the Command Line Tools did not finish within 30 minutes."
      say "Finish the installer (or run 'xcode-select --install' by hand), then run this again."
      exit 5
    fi
    say "  ${C_G}done${C_0} ($(xcode-select -p))"
  fi
fi

# ---- b. Homebrew ----------------------------------------------------------
STEP="Homebrew"
head2 "2/5 Homebrew"

if [ "$DO_BREW" -eq 1 ]; then
  say "  Homebrew's own installer runs next. It will ${C_B}ask for your password${C_0} and print"
  say "  everything it is about to do. Read it; it is not this script asking."
  if [ "$DRY" -eq 1 ]; then
    show "/bin/bash -c \"\$(curl -fsSL $BREW_INSTALLER_URL)\""
    BREW_BIN="/opt/homebrew/bin/brew"
  else
    # Run the official line exactly as Homebrew documents it, interactively — not
    # NONINTERACTIVE=1, so the user sees and approves each part of it and types their
    # own password. This script never runs sudo itself.
    /bin/bash -c "$(curl -fsSL "$BREW_INSTALLER_URL")"
    BREW_BIN="$(find_brew)" || die 1 "Homebrew installed but brew is still not at /opt/homebrew/bin or /usr/local/bin"
  fi
else
  info "  already installed ($BREW_BIN)"
fi

# Make brew usable in *this* process, whatever the profile says.
if [ "$DRY" -eq 1 ]; then
  show "eval \"\$($BREW_BIN shellenv)\""
else
  eval "$("$BREW_BIN" shellenv)"
fi

# Homebrew finishes by printing two lines to add to your shell profile, and not running them
# is the classic newcomer stall — the next command fails with "brew: command not found".
SHELLENV_LINE="eval \"\$($BREW_BIN shellenv)\""
if [ -f "$ZPROFILE" ] && grep -q 'brew shellenv' "$ZPROFILE" 2>/dev/null; then
  info "  $ZPROFILE already loads brew"
else
  say "  Adding the line Homebrew asks for to $ZPROFILE, so brew is on your PATH in new shells:"
  say "    ${C_D}$SHELLENV_LINE${C_0}"
  if [ "$DRY" -eq 1 ]; then
    show "printf '%s' '$SHELLENV_LINE' >> $ZPROFILE"
  else
    printf '\n# added by the claude-computer installer\n%s\n' "$SHELLENV_LINE" >> "$ZPROFILE"
  fi
fi

# ---- c. gh ----------------------------------------------------------------
STEP="the GitHub CLI"
head2 "3/5 The GitHub CLI"

if [ "$DO_GH" -eq 1 ]; then
  say "  Installing gh. No password needed."
  run "$BREW_BIN" install gh
else
  info "  already installed"
fi

if [ "$DO_GH_AUTH" -eq 1 ]; then
  say "  ${C_B}This next bit is yours.${C_0} gh will ask how you want to log in — take the defaults"
  say "  (GitHub.com, HTTPS, authenticate in a browser). Setup uses gh to make your private"
  say "  instance repo, so it has to be logged in; you need no SSH key now."
  if [ "$DRY" -eq 1 ]; then
    run gh auth login
  else
    gh auth login
    gh auth status >/dev/null 2>&1 || die 1 "gh is still not logged in — run 'gh auth login' and try again"
    GH_ACCOUNT="$(gh api user --jq .login 2>/dev/null || true)"
  fi
else
  info "  already logged in${GH_ACCOUNT:+ as $GH_ACCOUNT}"
fi

# ---- d. Claude Code -------------------------------------------------------
STEP="Claude Code"
head2 "4/5 Claude Code"

if [ "$DO_CLAUDE" -eq 1 ]; then
  say "  Installing the Claude Code cask. macOS may ask you to confirm the app the first time you open it."
  run "$BREW_BIN" install --cask claude-code
else
  info "  already installed — not adding a second copy"
fi

# ---- e. the product -------------------------------------------------------
head2 "5/5 The product"
install_product

# ---- handover -------------------------------------------------------------
handover

trap - ERR
exit 0
