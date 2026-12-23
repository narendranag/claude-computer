#!/usr/bin/env bash
# setup-tools.sh — the tools Homebrew can't install. `claude-computer setup` offers it right after the Brewfile.
#
# Usage: ./setup-tools.sh [--dry-run | --check] [--only NAME[,NAME…]]
#   --dry-run  print what would run, change nothing
#   --check    the same, and exit 1 if anything would run, 0 if there is nothing left to do
#   names: oh-my-zsh, runtimes, playwright, agent-reach, macparakeet, vscode, autoupdate
#
#   oh-my-zsh    curl installer, keeping the linked ~/.zshrc
#   runtimes     mise → Python + Node 26 (uv and pnpm come from the Brewfile)
#   playwright   Playwright CLI (uv tool, version pinned to match packs/research/bin/browse) + its bundled Chromium.
#                Headless browsing is Playwright's Chromium, never Google Chrome --headless;
#                the Chrome cask stays for the human and for Claude in Chrome.
#   agent-reach  Agent Reach (uv tool, pinned to a commit) + yt-dlp + mcporter with Exa, and its
#                skill in ~/.claude/skills. Zero-config channels only: web, YouTube, GitHub, RSS,
#                Exa search. Channels that need a cookie or a logged-in browser are the human's
#                to add — never passed here.
#   macparakeet  link macparakeet-cli from the app bundle into ~/.local/bin if it isn't on PATH
#   vscode       extensions from vscode-extensions.txt
#   autoupdate   daily `brew autoupdate` agent (upgrade + cleanup)
#
# Idempotent: each step checks before installing. A step with nothing to do prints "present" and runs nothing.
# Exit codes: 0 ok (with --check: nothing to do) · 1 a step failed (with --check: something is left to do) · 2 usage
set -euo pipefail
cd "$(dirname "$0")"

OMZ_INSTALLER="https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh"
PYTHON_VERSION="3.13"
NODE_VERSION="26"
PLAYWRIGHT_VERSION="1.63.0"   # keep in step with the header of packs/research/bin/browse
# Agent Reach is pinned to a commit, never main: it installs a skill Claude follows. A commit
# rather than a tag because the v1.5.0 tag predates `install --system` and hidden-input
# `configure`, and main still calls itself 1.5.0. bin/map-check reads this line.
AGENT_REACH_COMMIT="a19a171fa980a0785849596492e0af4db800c82f"   # main, 2026-09-15

dry=0; check=0; only=""
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry=1; shift ;;
    --check) dry=1; check=1; shift ;;
    --only) only=",${2:?},"; shift 2 ;;
    -h|--help) awk 'NR==1{next} /^#/{sub(/^# ?/,"");print;next}{exit}' "$0"; exit 0 ;;
    *) echo "setup-tools: unknown argument $1" >&2; exit 2 ;;
  esac
done

want() { [ -z "$only" ] || case "$only" in *",$1,"*) return 0 ;; *) return 1 ;; esac; }
pending=0
run() { if [ "$dry" -eq 1 ]; then echo "  $*"; pending=1; else "$@"; fi; }
step() { echo "→ $*"; }
fail=0

if want oh-my-zsh; then
  step "oh-my-zsh"
  if [ -d "$HOME/.oh-my-zsh" ]; then echo "  present"
  elif [ "$dry" -eq 1 ]; then  # never download in a dry run: the installer is fetched only when it runs
    run env RUNZSH=no KEEP_ZSHRC=yes CHSH=no sh -c "<the installer at $OMZ_INSTALLER>"
  else run env RUNZSH=no KEEP_ZSHRC=yes CHSH=no sh -c "$(curl -fsSL "$OMZ_INSTALLER")" || fail=1; fi
fi

if want runtimes; then
  step "mise: Python + Node $NODE_VERSION"
  if command -v mise >/dev/null; then
    if mise which python >/dev/null 2>&1 && mise which node >/dev/null 2>&1; then echo "  present"
    else run mise use --global "python@$PYTHON_VERSION" "node@$NODE_VERSION" || fail=1; fi
  else echo "  mise missing — run brew bundle first" >&2; fail=1; fi
fi

if want playwright; then
  step "Playwright $PLAYWRIGHT_VERSION + bundled Chromium"
  if command -v uv >/dev/null; then
    if "$HOME/.local/bin/playwright" --version 2>/dev/null | grep -qF "$PLAYWRIGHT_VERSION" \
       && ls -d "$HOME"/Library/Caches/ms-playwright/chromium-* "$HOME"/.cache/ms-playwright/chromium-* >/dev/null 2>&1; then echo "  present"
    else
      run uv tool install --force "playwright==$PLAYWRIGHT_VERSION" || fail=1
      run "$HOME/.local/bin/playwright" install chromium || fail=1
    fi
  else echo "  uv missing — run brew bundle first" >&2; fail=1; fi
  # Profiles may hold logged-in sessions: private to this user, never in a repo.
  if [ ! -d "$HOME/.config/browse/profiles" ] || [ "$(stat -f %Lp "$HOME/.config/browse/profiles" 2>/dev/null || stat -c %a "$HOME/.config/browse/profiles")" != 700 ]; then
    run mkdir -p "$HOME/.config/browse/profiles"
    run chmod 700 "$HOME/.config/browse" "$HOME/.config/browse/profiles"
  fi
fi

if want agent-reach; then
  step "Agent Reach ${AGENT_REACH_COMMIT:0:7} + yt-dlp + mcporter (zero-config channels)"
  # mcporter is an npm global. Right after the runtimes step npm may not be on PATH yet,
  # so fall back to running the installer inside mise's environment.
  via=""
  if ! command -v npm >/dev/null && command -v mise >/dev/null; then via="mise exec --"; fi
  if ! command -v uv >/dev/null; then echo "  uv missing — run brew bundle first" >&2; fail=1
  elif [ -z "$via" ] && ! command -v npm >/dev/null; then echo "  npm missing — run the runtimes step first" >&2; fail=1
  elif grep -qF "$AGENT_REACH_COMMIT" "$(uv tool dir 2>/dev/null)/agent-reach/uv-receipt.toml" 2>/dev/null \
       && [ -x "$HOME/.local/bin/yt-dlp" ] && [ -f "$HOME/.mcporter/mcporter.json" ]; then echo "  present"
  else
    run uv tool install --force "https://github.com/Panniantong/agent-reach/archive/$AGENT_REACH_COMMIT.zip" || fail=1
    run uv tool install "yt-dlp[default]" || fail=1
    # --system writes outside the tool's own venv: `npm install -g mcporter`, Exa in
    # ~/.mcporter/mcporter.json, yt-dlp's JS runtime in ~/.config/yt-dlp/config, and the skill
    # in ~/.claude/skills/agent-reach. No --channels: every optional one stores a cookie or
    # drives a logged-in browser, which is the human's decision and the human's step.
    # The installer copies its skill only into skill directories that already exist, and
    # ~/.claude/skills does not on a new machine.
    run mkdir -p "$HOME/.claude/skills"
    # shellcheck disable=SC2086  # $via is empty or three plain words
    run $via "$HOME/.local/bin/agent-reach" install --env=auto --system || fail=1
  fi
fi

if want macparakeet; then
  step "macparakeet-cli on PATH"
  bundle_cli="/Applications/MacParakeet.app/Contents/MacOS/macparakeet-cli"
  if command -v macparakeet-cli >/dev/null; then echo "  present: $(command -v macparakeet-cli)"
  elif [ -x "$bundle_cli" ]; then
    run mkdir -p "$HOME/.local/bin"
    run ln -sf "$bundle_cli" "$HOME/.local/bin/macparakeet-cli"
    echo "  Human steps, in the MacParakeet app: grant Microphone; grant Screen Recording (system audio for"
    echo "  meeting capture); download the Parakeet v3 model when onboarding offers it."
  else echo "  MacParakeet.app not installed — brew bundle first (Apple silicon only)" >&2; fi
fi

if want vscode; then
  step "VS Code extensions"
  if command -v code >/dev/null; then
    installed="$(code --list-extensions | tr '[:upper:]' '[:lower:]')"
    already=0; installed_n=0; failed_n=0
    # Read from a process substitution, not the right-hand side of a pipe: a loop in a
    # subshell cannot set fail, so every failed extension used to exit 0.
    # The dry-run echo is never redirected — `run … >/dev/null` in dry-run only echoes
    # the command, and the redirect used to swallow that echo, so nothing printed at all.
    while read -r ext; do
      if echo "$installed" | grep -qx "$(echo "$ext" | tr '[:upper:]' '[:lower:]')"; then
        already=$((already + 1)); continue
      fi
      if [ "$dry" -eq 1 ]; then
        run code --install-extension "$ext"
      elif run code --install-extension "$ext" >/dev/null 2>&1; then
        echo "  installed: $ext"; installed_n=$((installed_n + 1))
      else
        echo "  failed: $ext" >&2; failed_n=$((failed_n + 1)); fail=1
      fi
    done < <(grep -v '^[[:space:]]*#' vscode-extensions.txt | grep -v '^[[:space:]]*$')
    if [ "$dry" -eq 1 ]; then
      [ "$already" -gt 0 ] && echo "  $already already installed"
    else
      echo "  $installed_n installed, $failed_n failed, $already already installed"
    fi
  else echo "  code not on PATH — open VS Code once, run 'Shell Command: Install code in PATH'" >&2; fi
fi

if want autoupdate; then
  step "brew autoupdate (daily, upgrade + cleanup)"
  if brew autoupdate status 2>/dev/null | grep -qi "installed and running"; then echo "  running"
  else
    run brew tap domt4/autoupdate
    # Current Homebrew asks you to trust third-party tap commands before they run.
    if brew help trust >/dev/null 2>&1; then run brew trust --command domt4/autoupdate/autoupdate || fail=1; fi
    # A freshly erased Mac has no ~/Library/LaunchAgents, and autoupdate won't create it.
    run mkdir -p "$HOME/Library/LaunchAgents"
    run brew autoupdate start 86400 --upgrade --cleanup || fail=1
  fi
fi

[ "$check" -eq 1 ] && exit "$pending"
exit "$fail"
