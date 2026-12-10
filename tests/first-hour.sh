#!/usr/bin/env bash
# tests/first-hour.sh — the first hour, end to end, the way a stranger lives it, on a Mac in a throwaway
# HOME: install the product, open a new terminal, run setup, check the wiring, take an update, roll back.
#
# Usage: ./tests/first-hour.sh      (KEEP=1 leaves the temporary folder, read-only releases and all, for a look)
#
# It runs on a Mac (CI's macos runner, or yours): it needs real macOS tools (scutil's neighbours, zsh,
# Homebrew's age and sops) and real Claude Code. It never touches your real HOME: it replaces HOME, CC_HOME,
# CC_DATA, CLAUDE_CONFIG_DIR and the XDG folders before anything runs, and stops if HOME is not the
# throwaway one. gh is the one tool that must be signed out in there; if it is not, the test stops before
# it can make a repo anywhere.
#
# What is real: the product (this checkout, in a local source repo with two release tags), install.sh's
# phase 5, the ~/.zshrc block and the handover, `claude-computer setup` with the real age and sops, the
# real dotfiles, a new `zsh -ic` for every command that follows the install, the real Claude Code CLI
# (`claude plugin …` works signed out, so the marketplace, the plugin install, its update and its
# rollback are Claude Code's own), `doctor`, `map-check`, `update` with a CHANGELOG and a migration, and
# `rollback`.
# What is not: install.sh's phases 1–4 (Command Line Tools, Homebrew, gh, Claude Code) are not run: they are
# skipped by install.sh's test seam CC_INSTALL_TEST_ONLY_PRODUCT, because phase 3 ends in `gh auth login`,
# a person's step, and phase 4 is the cask the CI job installs itself. They are read for real once, as
# `install.sh --dry-run` against this Mac. The Mac's name is a stand-in (a stub `scutil`), so the machine
# is called "firsthour" whatever the runner is called, and nothing leaves the machine: no GitHub, no sign-in.
#
# CC_FIRST_HOUR_STUB_CLAUDE=1 swaps a stub for Claude Code (a Mac without it). CI uses the real one.
#
# Cases: (1) the machine is a stranger's: gh signed out, no git identity · (2) install.sh --dry-run reads
# this Mac and changes nothing · (3) install.sh, phase 5, --no-setup: the product, the wrappers, the settings,
# the plugin, the block in ~/.zshrc · (4) a new terminal finds the tool and CC_HOME · (5) setup in it: the
# instance, the machine file, the encrypted store, the dotfiles with backups, the settings, the plugin,
# the remote "needs you" · (6) doctor, the version, map-check · (7) setup again changes nothing · (8)
# install.sh again, now with the handover · (9) update: CHANGELOG, a migration, the plugin moves · (10)
# rollback · (11) a pack: `pack add research --yes` with Homebrew a stand-in, its tool run by name from a new
# terminal, the real Claude Code holding its plugin, doctor, then `pack remove research` leaves the first hour as it was
#
# Exit codes: 0 every case passed · 1 a case failed · 3 a needed tool is missing, or this is not a Mac
#
# bash 3.2: no associative arrays, no mapfile, no ${x^^}.
# SC2015: `ok` and `bad` never fail, so A && ok || bad is if-then-else here.
# SC2016: the single-quoted shell lines are run by another shell, on purpose.
# shellcheck disable=SC2015,SC2016
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
[ "$(uname -s)" = Darwin ] || { echo "tests/first-hour.sh: the first hour is a Mac's; this is $(uname -s)" >&2; exit 3; }
STUB_CLAUDE="${CC_FIRST_HOUR_STUB_CLAUDE:-0}"
need="uv jq git tar age age-keygen sops zsh"
[ "$STUB_CLAUDE" = 1 ] || need="$need claude"
for t in $need; do command -v "$t" > /dev/null || { echo "tests/first-hour.sh: needs $t" >&2; exit 3; }; done
UV_PYTHON="$(uv python find '>=3.11' 2> /dev/null)" || { echo "tests/first-hour.sh: needs a Python 3.11 or newer for uv to run claude-computer" >&2; exit 3; }

REAL_HOME="${HOME:-}"
LOGIN_HOME="$(eval printf '%s' "~$(id -un)")"
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-first-hour.XXXXXX")" && pwd -P)"
# Releases are read-only on purpose; make them writable again before removing them.
trap '[ -n "${KEEP:-}" ] || { chmod -R u+w "$WORK" 2> /dev/null; rm -rf "$WORK"; }' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
check_exit() { if [ "$1" = "$2" ]; then ok "exit $2"; else bad "exit: want $1, got $2 ($(tail -n 6 "$WORK/err" "$WORK/out" 2> /dev/null | tr '\n' '|'))"; fi; }
says()  { if grep -qF -- "$1" "$WORK/out" "$WORK/err"; then ok "says: $1"; else bad "no '$1' in the output"; fi; }
silent() { if grep -qF -- "$1" "$WORK/out" "$WORK/err"; then bad "says '$1'"; else ok "silent on: $1"; fi; }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
banner() { printf '\n%s\n' "== $1"; }

# ------------------------------------------------------------------ the throwaway machine
# Everything a tool writes goes under $WORK/home. The guard runs again before each case that writes.
export HOME="$WORK/home"
mkdir -p "$HOME"
export CC_HOME="$HOME/claude-computer" CC_DATA="$HOME/.local/share/claude-computer" CLAUDE_CONFIG_DIR="$HOME/.claude"
export XDG_DATA_HOME="$HOME/.local/share" XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache" XDG_STATE_HOME="$HOME/.local/state"
export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/keys.txt" GH_CONFIG_DIR="$HOME/.config/gh"
unset CC_PRODUCT CC_SOURCE CC_SECRETS_FILE CC_ALLOW_PUBLIC_REPO ZDOTDIR GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
export GIT_CONFIG_NOSYSTEM=1 NO_COLOR=1 UV_PYTHON UV_PYTHON_DOWNLOADS=never
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_ENV_HINTS=1
export DISABLE_AUTOUPDATER=1 DISABLE_TELEMETRY=1 CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1

guard_home() {
  local d
  for d in "$HOME" "$CC_HOME" "$CC_DATA" "$CLAUDE_CONFIG_DIR" "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME" "$SOPS_AGE_KEY_FILE" "$GH_CONFIG_DIR"; do
    case "$d" in "$WORK"/*) ;; *) echo "tests/first-hour.sh: refusing to run: $d is not inside the throwaway folder $WORK" >&2; exit 1 ;; esac
  done
  if [ "$HOME" = "$REAL_HOME" ] || [ "$HOME" = "$LOGIN_HOME" ] || [ "$HOME" = "/" ]; then
    echo "tests/first-hour.sh: refusing to run: HOME is your real one" >&2; exit 1
  fi
}
guard_home

# A PATH of its own: the tools the first hour needs, then the system's. Nothing from the real PATH
# (a fleet's own bin/, a mise shim, a second claude) is in it, as on a Mac that has just been set up.
STUBS="$WORK/stubs"
TOOLS="$WORK/tools"
mkdir -p "$STUBS" "$TOOLS"
for t in uv jq age age-keygen sops gh brew claude; do
  p="$(command -v "$t" 2> /dev/null)" && ln -s "$p" "$TOOLS/$t"
done
# The Mac's name is a stand-in, so the machine is "firsthour" on any runner; every other question goes to the real scutil.
cat > "$STUBS/scutil" <<'EOF'
#!/bin/sh
if [ "$*" = "--get LocalHostName" ]; then echo firsthour; else exec /usr/sbin/scutil "$@"; fi
EOF
chmod +x "$STUBS/scutil"
if [ "$STUB_CLAUDE" = 1 ]; then
  # fakes the marketplace and plugin state in $STUB_STATE, as tests/setup.sh does
  export STUB_STATE="$WORK/stub-state"
  mkdir -p "$STUB_STATE"
  cat > "$STUBS/claude" <<'EOF'
#!/bin/sh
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
    grep -q "^$1 " "$S/plugins" 2> /dev/null || exit 1
    grep -v "^$1 " "$S/plugins" > "$S/plugins.new"; mv "$S/plugins.new" "$S/plugins" ;;
  list)
    if [ -s "$S/plugins" ]; then jq -R -s -c '[split("\n")[] | select(length > 0) | split(" ") | {id: .[0], version: .[1], scope: "user"}]' "$S/plugins"; else echo '[]'; fi ;;
esac
EOF
  chmod +x "$STUBS/claude"
fi
PATH="$STUBS:$TOOLS:/usr/bin:/bin:/usr/sbin:/sbin"
export PATH

# What a new terminal gets: HOME and PATH, and nothing else. CC_HOME, CC_DATA and the PATH folders must come
# from the files in HOME, as they do for a stranger.
inzsh() { # inzsh <shell line> → $WORK/out, $WORK/err; exit status returned
  guard_home
  env -i HOME="$HOME" PATH="$PATH" TERM=dumb NO_COLOR=1 UV_PYTHON="$UV_PYTHON" UV_PYTHON_DOWNLOADS=never GIT_CONFIG_NOSYSTEM=1 \
    HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_ENV_HINTS=1 DISABLE_AUTOUPDATER=1 DISABLE_TELEMETRY=1 \
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 STUB_STATE="${STUB_STATE:-}" \
    zsh -ic "$1" < /dev/null > "$WORK/out" 2> "$WORK/err"
}
run() { "$@" > "$WORK/out" 2> "$WORK/err" < /dev/null; }
installer() { # installer <args…>: install.sh with its phase-5 seam; a terminal is claimed because there is none in CI
  guard_home
  CC_INSTALL_TEST_ONLY_PRODUCT=1 CC_INSTALL_TEST_TTY=1 run "$ROOT/install.sh" "$@"
}
settings() { jq -r "$1" "$CLAUDE_CONFIG_DIR/settings.json"; }
plugin_version() { claude plugin list --json 2> /dev/null | jq -r --arg id "${1:-operator@operator}" '.[] | select(.id == $id) | .version'; }
cur() { basename "$(readlink "$CC_DATA/current")"; }
step() { sed -En "s/^  (ok|done|skipped|needs you|not checked|failed) +$1 .*/\1/p" "$WORK/out"; } # after a human-form setup run
doctor_clean() { # doctor_clean <what> — every check ok, none "not checked"
  inzsh 'claude-computer doctor --json'; check_exit 0 $?
  is "$(jq -r '.ok' "$WORK/out")" true "$1: doctor ok"
  is "$(jq -r '[.checks[] | select(.status != "ok")] | length' "$WORK/out")" 0 "$1: every doctor check ok, none \"not checked\""
  is "$(jq -r '[.checks[].id] | join(",")' "$WORK/out")" "current,wrappers,path,settings,plugin-live,instance" "$1: the checks doctor made"
}

# ------------------------------------------------------------------ (1) a stranger's machine
banner "(1) the machine is a stranger's"
case "$(command -v claude)" in "$TOOLS"/claude | "$STUBS"/claude) ok "claude on PATH: $(readlink "$TOOLS/claude" 2> /dev/null || echo the stub)" ;; *) bad "unexpected claude: $(command -v claude)" ;; esac
if command -v gh > /dev/null && gh auth status > /dev/null 2>&1; then
  echo "tests/first-hour.sh: refusing to run: gh is signed in inside the throwaway HOME; setup could make a repo" >&2
  exit 1
fi
ok "gh is signed out here (or not installed): setup cannot reach any GitHub account"
[ -z "$(git config --global user.email 2> /dev/null)" ] && ok "no git identity, as on a new Mac" || bad "a git identity is set: $(git config --global user.email)"
is "$(scutil --get LocalHostName)" firsthour "this Mac is called firsthour"
have=""
for f in .zshrc .zshenv .claude claude-computer .gitconfig; do [ -e "$HOME/$f" ] && have="$have $f"; done
is "$have" "" "HOME has no .zshrc, .claude, .gitconfig or instance yet"

# ------------------------------------------------------------------ a source repo: the checkout, two releases
SRC="$WORK/src"
GITC="git -c user.name=maintainer -c user.email=maintainer@example.com -C $SRC"
mkdir -p "$SRC"
# tracked files and new ones that are not ignored: the working tree under test, uncommitted edits included
git ls-files -z -c -o --exclude-standard | while IFS= read -r -d '' f; do [ -e "$f" ] && printf '%s\0' "$f"; done > "$WORK/files.lst"
tar --null -T "$WORK/files.lst" -cf - | tar -C "$SRC" -xf -
git -C "$SRC" init -q -b main
# No background maintenance: git 2.5x starts `maintenance run --auto --detach` after a commit, and a
# repack that lands while `claude-computer install` mirrors this repo deletes the loose objects it copies.
git -C "$SRC" config maintenance.auto false
git -C "$SRC" config gc.auto 0
release() { # release <tag> <changelog> — the version everywhere plugin-layout.sh checks, a CHANGELOG, a tag
  local v="${1#v}"
  jq --arg v "$v" '.version = $v' "$SRC/claude/.claude-plugin/plugin.json" > "$WORK/pj" && cp "$WORK/pj" "$SRC/claude/.claude-plugin/plugin.json"
  printf '%s\n' "$1" > "$SRC/.template-version"
  sed -i.bak "s/^VERSION=\".*\"\$/VERSION=\"$v\"/" "$SRC/install.sh" && rm "$SRC/install.sh.bak"
  printf '%s' "$2" > "$SRC/CHANGELOG.md"
  $GITC add -A && $GITC commit -q -m "release $1" && $GITC tag "$1"
}
CL1='# Changelog

## [Unreleased]

## [1.0.0-hour.1] — 2026-01-01

- the first release
'
CL2='# Changelog

## [Unreleased]

## [1.0.0-hour.2] — 2026-01-02

- the second release: a migration writes a marker file into your instance

## [1.0.0-hour.1] — 2026-01-01

- the first release
'
release v1.0.0-hour.1 "$CL1"

# ------------------------------------------------------------------ (2) install.sh --dry-run against this Mac
banner "(2) install.sh --dry-run reads this Mac and changes nothing"
before="$(find "$HOME" | sort | wc -l | tr -d ' ')"
CC_INSTALL_TEST_SKIP_NET=1 run "$ROOT/install.sh" --dry-run --yes --source "$SRC"; check_exit 0 $?
says "Dry run: here is every command it would run."
says "Homebrew ("
says "gh is not logged in"
says "1/5 Xcode Command Line Tools"
says "5/5 The product"
is "$(find "$HOME" | sort | wc -l | tr -d ' ')" "$before" "a dry run wrote nothing"

# ------------------------------------------------------------------ (3) install.sh, phase 5
banner "(3) install.sh: the product, the wrappers, the settings, the plugin, the block in ~/.zshrc"
installer --yes --no-setup --source "$SRC"; check_exit 0 $?
says "5/5 The product"
says "the product is installed"
says "Next: open a new terminal window, then run claude-computer setup."
is "$(cur)" "v1.0.0-hour.1" "current is the first release"
[ -x "$CC_DATA/bin/claude-computer" ] && [ -x "$CC_DATA/bin/map-check" ] && [ -x "$CC_DATA/bin/secrets" ] && ok "the product's tools are wrapped" || bad "wrappers missing in $CC_DATA/bin"
is "$(grep -c '^# >>> claude-computer >>>$' "$HOME/.zshrc")" 1 "one claude-computer block in ~/.zshrc"
is "$(settings '.env.CC_HOME')" "$CC_HOME" "settings: env.CC_HOME"
is "$(settings '.env.CC_PRODUCT')" "$CC_DATA/releases/v1.0.0-hour.1" "settings: env.CC_PRODUCT is the release"
is "$(settings '.enabledPlugins["operator@operator"]')" true "settings: operator@operator enabled"
is "$(plugin_version)" "1.0.0-hour.1" "Claude Code lists operator@operator at the first release"
[ ! -e "$CC_HOME" ] && ok "no instance yet: that is setup's job" || bad "the installer made $CC_HOME"

# ------------------------------------------------------------------ (4) a new terminal
banner "(4) a new terminal finds the tool and CC_HOME"
inzsh 'printf "%s|%s|%s\n" "$CC_HOME" "$(command -v claude-computer)" "$(claude-computer version --json | jq -r .product)"'; check_exit 0 $?
is "$(tail -n 1 "$WORK/out")" "$CC_HOME|$CC_DATA/bin/claude-computer|v1.0.0-hour.1" "zsh -ic: CC_HOME, claude-computer on PATH, and it runs"

# ------------------------------------------------------------------ (5) setup, in that terminal
banner "(5) claude-computer setup --non-interactive --no-remote --host firsthour"
DATE="$(date +%Y%m%d)"
inzsh 'claude-computer setup --non-interactive --no-remote --packages check --host firsthour'; check_exit 0 $?
says "claude-computer setup"
for s in host instance remote packages map secrets dotfiles settings plugin protection map-check brains commit doctor; do
  [ -n "$(step "$s")" ] && ok "step: $s ($(step "$s"))" || bad "no step line for $s"
done
silent "failed "
is "$(step host)" "done" "host"
is "$(step instance)" "done" "instance"
is "$(step remote)" skipped "remote: --no-remote keeps it local"
case "$(step packages)" in ok | skipped | "not checked") ok "packages: $(step packages), checked and nothing installed" ;; *) bad "packages: '$(step packages)'" ;; esac
is "$(step map)" "done" "map"
is "$(step secrets)" "done" "secrets"
is "$(step dotfiles)" "done" "dotfiles"
is "$(step plugin)" "done" "plugin"
is "$(step commit)" "skipped" "commit: nothing left to commit, secrets init committed the machine file"
case "$(step doctor)" in done) ok "doctor: done" ;; *) bad "doctor: $(step doctor)" ;; esac
# the instance
for f in instance.toml CLAUDE.md TASKS.md DECISIONS.md brains.toml packs.toml secrets/secrets.example.yaml settings.overlay.example.json; do
  [ -f "$CC_HOME/$f" ] && ok "instance: $f" || bad "instance: no $f"
done
grep -q '^schema = 1$' "$CC_HOME/instance.toml" && grep -q '^host = "firsthour"$' "$CC_HOME/instance.toml" && ok "instance.toml: schema 1, host firsthour" || bad "instance.toml not filled"
is "$(git -C "$CC_HOME" rev-list --count HEAD)" 2 "the instance has two commits: setup's, and secrets init's"
is "$(git -C "$CC_HOME" log --format=%s | tail -n 1)" "[firsthour] setup: the instance, from the product's templates" "the first commit"
case "$(git -C "$CC_HOME" log -n 1 --format=%s)" in "[firsthour] secrets:"*) ok "the second commit is secrets init's" ;; *) bad "the second commit: $(git -C "$CC_HOME" log -n 1 --format=%s)" ;; esac
is "$(git -C "$CC_HOME" status --porcelain | wc -l | tr -d ' ')" 0 "the instance is clean"
is "$(git -C "$CC_HOME" config --get core.hooksPath)" ".githooks" "the instance scans for secrets on commit"
is "$(git -C "$CC_HOME" log --format=%ae | sort -u)" "firsthour@localhost" "committed under an identity of its own: git had none"
git -C "$CC_HOME" remote get-url origin > /dev/null 2>&1 && bad "a remote was set" || ok "no remote"
# the machine file
M="$CC_HOME/machines/firsthour.md"
grep -q '^host: firsthour$' "$M" && grep -qE '^os: macOS ' "$M" && ok "machines/firsthour.md: host, os" || bad "machine file not filled"
grep -qE '^age_recipient: age1[a-z0-9]+' "$M" && ok "machines/firsthour.md: age_recipient recorded" || bad "no age_recipient"
# the secrets store: real age and sops
[ -f "$SOPS_AGE_KEY_FILE" ] && ok "an age key in the throwaway HOME" || bad "no age key"
is "$(stat -f %Lp "$SOPS_AGE_KEY_FILE")" 600 "the age key is mode 600"
is "$(sops filestatus "$CC_HOME/secrets/secrets.yaml" 2> /dev/null | jq -r .encrypted)" true "secrets/secrets.yaml is encrypted"
grep -qF "$(sed -En 's/^age_recipient: (age1[a-z0-9]+).*/\1/p' "$M")" "$CC_HOME/.sops.yaml" && ok ".sops.yaml names this Mac's key" || bad ".sops.yaml does not name this Mac's key"
# dotfiles, linked, with backups
is "$(readlink "$HOME/.zshrc")" "$CC_DATA/current/dotfiles/zshrc" "the ~/.zshrc is a link into the current release"
grep -qxF '# >>> claude-computer >>>' "$HOME/.zshrc.backup-$DATE" && ok "the installer's ~/.zshrc moved to .zshrc.backup-$DATE" || bad "no .zshrc.backup-$DATE with the block in it"
for pair in .zshenv:zshenv .config/ripgrep/ripgreprc:ripgreprc .config/starship.toml:starship.toml .config/ghostty/config.ghostty:ghostty.config .config/herdr/config.toml:herdr.toml .gitignore_global:gitignore_global .editorconfig:editorconfig; do
  [ "$(readlink "$HOME/${pair%%:*}")" = "$CC_DATA/current/dotfiles/${pair#*:}" ] && ok "linked: ~/${pair%%:*}" || bad "not linked: ~/${pair%%:*}"
done
[ ! -e "$HOME/.gitconfig" ] && ok "no ~/.gitconfig made: it is the person's to write" || bad "a ~/.gitconfig appeared"
# settings and plugin
is "$(settings '.env.CC_PRODUCT')" "$CC_DATA/releases/v1.0.0-hour.1" "settings: env.CC_PRODUCT"
is "$(settings '.extraKnownMarketplaces.operator.source.path')" "$CC_DATA/current" "settings: the operator marketplace is current"
is "$(settings '.enabledPlugins["operator@operator"]')" true "settings: the plugin enabled"
is "$(plugin_version)" "1.0.0-hour.1" "Claude Code has operator@operator at the first release"
# what is left for the person
says "Needs you"
says "secrets backup-key"
says "write ~/.gitconfig"
silent "gh auth login"  # --no-remote: the remote was not asked for
inzsh 'secrets status'; check_exit 0 $?

# ------------------------------------------------------------------ (6) doctor, version, map-check
banner "(6) doctor, version, map-check"
inzsh 'brains-audit claude-computer --json'
is "$(jq -r '.[0].checks.hook.state' "$WORK/out")" pass "brains-audit: the new instance's secret-scan hook meets the standard"
is "$(jq -c '[.[0].findings[] | select(.check != "hook") | .check]' "$WORK/out")" "[]" "brains-audit: the new instance, workflow and all, has no other finding"
# the instance's CI: it names the product's repository, from the release's UPSTREAM file
[ -f "$CC_HOME/.github/workflows/ci.yml" ] && ok "instance: .github/workflows/ci.yml" || bad "instance: no .github/workflows/ci.yml"
want="$(sed -En 's#^https://github\.com/([^/]+/[^/]+)\.git$#\1#p' "$ROOT/UPSTREAM")"
is "$(sed -En 's/^  PRODUCT_REPO: "(.*)"$/\1/p' "$CC_HOME/.github/workflows/ci.yml")" "$want" "the instance's CI names the product's repository, from UPSTREAM"
# your own tool: made in the instance, run by name, listed as yours, its test passes (no CC_PRODUCT here: it finds the product through claude-computer)
inzsh 'new-tool hello'; check_exit 0 $?
inzsh 'hello --json'; check_exit 0 $?
is "$(jq -r .ok "$WORK/out")" true "your own tool runs by name from the instance"
inzsh 'claude-computer tools --json'; check_exit 0 $?
is "$(jq -r '[.tools[] | select(.name == "hello")] | map(.origin) | join(",")' "$WORK/out")" yours "claude-computer tools lists it as yours"
is "$(jq -r '[.tools[] | select(.name == "new-tool")] | map(.origin) | join(",")' "$WORK/out")" product "and new-tool as the product's"
inzsh 'cd "$CC_HOME" && ./tests/hello.sh'; check_exit 0 $?
rm -rf "${CC_HOME:?}/bin" "${CC_HOME:?}/tests"
is "$(git -C "$CC_HOME" status --porcelain | wc -l | tr -d ' ')" 0 "the instance is clean again"
doctor_clean "after setup"
inzsh 'claude-computer version --json'; check_exit 0 $?
is "$(jq -r '[.product, .plugin] | join(" ")' "$WORK/out")" "v1.0.0-hour.1 1.0.0-hour.1" "version: the release and the plugin"
is "$(jq -r .instance "$WORK/out")" "$(git -C "$CC_HOME" rev-parse --short HEAD)" "version: the instance's commit"
# A fresh Mac drifts from its map in ways that are its own (what the runner has installed): map-check must run and say so,
# not crash. What the first hour wires itself must not drift.
inzsh 'map-check --host firsthour'; rc=$?
case "$rc" in 0 | 1) ok "map-check ran (exit $rc: $(tail -n 1 "$WORK/out"))" ;; *) bad "map-check exit $rc: $(tail -n 3 "$WORK/err" "$WORK/out" | tr '\n' '|')" ;; esac
inzsh 'map-check --host firsthour --only secrets,settings,ripgrep'; check_exit 0 $?

# ------------------------------------------------------------------ (7) setup again
banner "(7) setup again changes nothing"
COMMITS="$(git -C "$CC_HOME" rev-list --count HEAD)"
inzsh 'claude-computer setup --non-interactive --no-remote --packages check --host firsthour --json'; check_exit 0 $?
is "$(jq -r '.steps[] | select(.name == "instance") | .status' "$WORK/out")" skipped "instance: adopted"
is "$(jq -r '.steps[] | select(.name == "secrets") | .status' "$WORK/out")" skipped "secrets: already made"
is "$(jq -r '.steps[] | select(.name == "dotfiles") | .status' "$WORK/out")" skipped "dotfiles: already linked"
is "$(jq -r '[.steps[] | select(.status == "failed")] | length' "$WORK/out")" 0 "no step failed"
is "$(git -C "$CC_HOME" rev-list --count HEAD)" "$COMMITS" "no new commit"
is "$(find "$HOME" -maxdepth 1 -name '.zshrc.backup-*' | wc -l | tr -d ' ')" 1 "no second backup"

# ------------------------------------------------------------------ (8) install.sh again, with the handover
banner "(8) install.sh again, with the handover"
installer --yes --source "$SRC"; check_exit 0 $?
says "is a link (your dotfiles, from setup)"
says "setup is done."
is "$(cur)" "v1.0.0-hour.1" "the install never moves to another release"
is "$(git -C "$CC_HOME" rev-list --count HEAD)" "$COMMITS" "setup, run by the handover, changed nothing"
doctor_clean "after the second install"

# ------------------------------------------------------------------ (9) update
banner "(9) update to the second release"
mkdir -p "$SRC/migrations"
cat > "$SRC/migrations/v1.0.0-hour.2.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
: "${CC_HOME:?}"
printf '%s in %s\n' "$(basename "$CC_PRODUCT")" "$(pwd -P)" > "$CC_HOME/.first-hour-migration"
EOF
chmod +x "$SRC/migrations/v1.0.0-hour.2.sh"
release v1.0.0-hour.2 "$CL2"
inzsh 'claude-computer update --check'; check_exit 1 $?
says "v1.0.0-hour.1 → v1.0.0-hour.2"
inzsh 'claude-computer update --yes'; check_exit 0 $?
says "the second release"
silent "- the first release"
says "migration: v1.0.0-hour.2.sh"
is "$(cur)" "v1.0.0-hour.2" "current moved"
is "$(cat "$CC_DATA/previous")" "v1.0.0-hour.1" "previous is the release left"
is "$(cat "$CC_HOME/.first-hour-migration" 2> /dev/null)" "v1.0.0-hour.2 in $CC_HOME" "the migration ran in the instance and left its marker"
inzsh 'claude-computer version --json'; check_exit 0 $?
is "$(jq -r '[.product, .plugin] | join(" ")' "$WORK/out")" "v1.0.0-hour.2 1.0.0-hour.2" "version shows the new release"
is "$(plugin_version)" "1.0.0-hour.2" "Claude Code moved the plugin to the second release"
is "$(settings '.env.CC_PRODUCT')" "$CC_DATA/releases/v1.0.0-hour.2" "settings follow"
is "$(readlink "$HOME/.zshrc")" "$CC_DATA/current/dotfiles/zshrc" "the dotfiles follow current"
doctor_clean "after the update"
inzsh 'claude-computer update --check'; check_exit 0 $?
says "v1.0.0-hour.2 is up to date"

# ------------------------------------------------------------------ (10) rollback
banner "(10) rollback"
inzsh 'claude-computer rollback --yes'; check_exit 0 $?
is "$(cur)" "v1.0.0-hour.1" "the first release is current again"
is "$(plugin_version)" "1.0.0-hour.1" "Claude Code moved the plugin back"
is "$(settings '.env.CC_PRODUCT')" "$CC_DATA/releases/v1.0.0-hour.1" "settings went back"
inzsh 'claude-computer version --json'; check_exit 0 $?
is "$(jq -r '[.product, .plugin] | join(" ")' "$WORK/out")" "v1.0.0-hour.1 1.0.0-hour.1" "version shows the old release"
[ -f "$CC_HOME/.first-hour-migration" ] && ok "a rollback leaves what the migration wrote, and runs none" || bad "the marker is gone"
doctor_clean "after the rollback"

# ------------------------------------------------------------------ (11) a pack
banner "(11) a pack: research, on and off"
# Homebrew is a stand-in here: nothing is installed. It says jq is missing until it is "installed".
cat > "$STUBS/brew" <<'EOF'
#!/bin/sh
echo "$*" >> "$BREW_LOG"
case "$1" in
  list) [ -f "$BREW_LOG.have" ] && grep -qx "$3" "$BREW_LOG.have" && { echo "$3 1.0"; exit 0; }; exit 1 ;;
  install) shift; for p in "$@"; do echo "$p" >> "$BREW_LOG.have"; done ;;
esac
EOF
chmod +x "$STUBS/brew"
export BREW_LOG="$WORK/brew.log"
inzsh 'claude-computer pack list'; check_exit 0 $?
says "research"
inzsh 'command -v tavily'; check_exit 1 $?
# the new shell's own startup file puts the real Homebrew first, so the stand-in goes first on this one command's PATH
inzsh 'PATH="'"$STUBS"':$PATH" BREW_LOG="'"$BREW_LOG"'" claude-computer pack add research --yes'; check_exit 0 $?
says "installed jq"
says "secrets set tavily.api_key"
says "not checked: you need"
says "To undo: claude-computer pack remove research"
grep -qx 'install jq' "$BREW_LOG" && ok "Homebrew was asked for jq, once" || bad "brew log: $(cat "$BREW_LOG" 2> /dev/null)"
inzsh 'command -v tavily'; check_exit 0 $?
is "$(tail -n 1 "$WORK/out")" "$CC_DATA/bin/tavily" "a new terminal finds tavily by name"
inzsh 'tavily --help'; check_exit 0 $?
says "tavily"
inzsh 'browse --help'; check_exit 0 $?
is "$(settings '.enabledPlugins["operator-research@operator"]')" true "settings: operator-research@operator enabled"
is "$(plugin_version operator-research@operator)" "1.0.0" "Claude Code lists operator-research@operator at the pack's version"
is "$(grep -c '^enabled = \["research"\]$' "$CC_HOME/packs.toml")" 1 "packs.toml: research is on, comments kept"
grep -q '^# packs.toml' "$CC_HOME/packs.toml" && ok "packs.toml keeps its header" || bad "packs.toml lost its comments"
inzsh 'claude-computer pack doctor research --json'; check_exit 1 $?
is "$(jq -r '[.checks[] | select(.id == "research/tools" or .id == "research/plugin" or .id == "research/brew") | .status] | unique | join(",")' "$WORK/out")" ok "doctor: the tools, the plugin and the package are ok"
is "$(jq -r '[.checks[] | select(.id == "research/secret") | .status] | unique | join(",")' "$WORK/out")" problem "doctor: the keys are not set, which is the person's step"
inzsh 'claude-computer doctor --json'
is "$(jq -r '[.checks[].id | select(startswith("research"))] | length > 0' "$WORK/out")" true "the core doctor reports the pack too"
inzsh 'claude-computer pack remove research'; check_exit 0 $?
inzsh 'command -v tavily'; check_exit 1 $?
is "$(plugin_version operator-research@operator)" "" "Claude Code lost the pack's plugin"
is "$(plugin_version)" "1.0.0-hour.1" "…and kept the core's"
is "$(settings '.enabledPlugins["operator-research@operator"]')" null "settings: the pack's plugin is no longer enabled"
doctor_clean "after the pack was removed"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
