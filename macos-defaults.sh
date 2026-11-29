#!/usr/bin/env bash
# macos-defaults.sh — opinionated macOS settings for a new Mac. `claude-computer setup` offers it, setting by setting.
#
# Usage: ./macos-defaults.sh [--dry-run | --check]
#   (none)     write each setting that is not already as listed below; restart Finder, Dock and the menu bar if any changed
#   --dry-run  list every setting in plain words, marked "set" or "will change"; change nothing
#   --check    list only the settings that are not as listed; change nothing; exit 1 if there are any
#
# Every setting is one `setting` line below; delete what you don't want before running. A setting already
# at its value is left alone, so a second run changes nothing. Some take effect after logout. Nothing here needs sudo.
# Exit codes: 0 ok (with --check: every setting is already set) · 1 a write failed (with --check: some are not set) · 2 usage
set -euo pipefail

mode="write"
case "${1:-}" in
  "") ;;
  --dry-run) mode=dry ;;
  --check) mode=check ;;
  -h|--help) awk 'NR==1{next} /^#/{sub(/^# ?/,"");print;next}{exit}' "$0"; exit 0 ;;
  *) echo "macos-defaults: unknown argument $1 (--help lists them)" >&2; exit 2 ;;
esac
[ $# -le 1 ] || { echo "macos-defaults: one argument at most (--help lists them)" >&2; exit 2; }

differ=0; changed=0; failed=0; same=0

# setting "<in plain words>" <domain> <key> <-type> <value>
setting() {
  local words="$1" domain="$2" key="$3" type="$4" value="$5" want cur
  # what `defaults read` prints for the value just written
  case "$type:$value" in -bool:true) want=1 ;; -bool:false) want=0 ;; *) want="$value" ;; esac
  cur="$(defaults read "$domain" "$key" 2>/dev/null)" || cur=""
  if [ "$cur" = "$want" ]; then
    same=$((same + 1))
    [ "$mode" = dry ] && echo "  set          $words"
    return 0
  fi
  differ=$((differ + 1))
  case "$mode" in
    dry|check) echo "  will change  $words" ;;
    write)
      if defaults write "$domain" "$key" "$type" "$value"; then changed=$((changed + 1)); echo "  changed      $words"
      else failed=$((failed + 1)); echo "  failed       $words" >&2; fi ;;
  esac
}

# --- Keyboard ------------------------------------------------------------------
setting "Keyboard: keys repeat fast when held" NSGlobalDomain KeyRepeat -int 2
setting "Keyboard: repeat starts after a short delay" NSGlobalDomain InitialKeyRepeat -int 15
setting "Keyboard: holding a key repeats it instead of showing accents" NSGlobalDomain ApplePressAndHoldEnabled -bool false
setting "Typing: no automatic spelling correction" NSGlobalDomain NSAutomaticSpellingCorrectionEnabled -bool false
setting "Typing: no curly quotes (code stays code)" NSGlobalDomain NSAutomaticQuoteSubstitutionEnabled -bool false
setting "Typing: no automatic long dashes" NSGlobalDomain NSAutomaticDashSubstitutionEnabled -bool false

# --- Finder ----------------------------------------------------------------------
setting "Finder: always show file extensions" NSGlobalDomain AppleShowAllExtensions -bool true
setting "Finder: show hidden files" com.apple.finder AppleShowAllFiles -bool true
setting "Finder: show the path bar" com.apple.finder ShowPathbar -bool true
setting "Finder: show the status bar" com.apple.finder ShowStatusBar -bool true
setting "Finder: open folders as a list" com.apple.finder FXPreferredViewStyle -string "Nlsv"
setting "Finder: folders sort before files" com.apple.finder _FXSortFoldersFirst -bool true
setting "Finder: search the current folder first" com.apple.finder FXDefaultSearchScope -string "SCcf"
setting "Finder: no warning when you rename an extension" com.apple.finder FXEnableExtensionChangeWarning -bool false
setting "Finder: no .DS_Store files on network drives" com.apple.desktopservices DSDontWriteNetworkStores -bool true
setting "Finder: no .DS_Store files on USB drives" com.apple.desktopservices DSDontWriteUSBStores -bool true

# --- Dock ------------------------------------------------------------------------
setting "Dock: hides itself until the pointer reaches it" com.apple.dock autohide -bool true
setting "Dock: appears with no delay" com.apple.dock autohide-delay -float 0
setting "Dock: icons are 44 points" com.apple.dock tilesize -int 44
setting "Dock: no recent apps section" com.apple.dock show-recents -bool false
setting "Spaces: stay in the order you put them" com.apple.dock mru-spaces -bool false

# --- Hot corners (bottom-right: Lock Screen) -------------------------------------
setting "Hot corner: bottom-right locks the screen" com.apple.dock wvous-br-corner -int 13
setting "Hot corner: bottom-right needs no modifier key" com.apple.dock wvous-br-modifier -int 0

# --- Screenshots -----------------------------------------------------------------
[ "$mode" != write ] || [ -d "$HOME/Pictures/Screenshots" ] || mkdir -p "$HOME/Pictures/Screenshots"
setting "Screenshots: saved in ~/Pictures/Screenshots" com.apple.screencapture location -string "$HOME/Pictures/Screenshots"
setting "Screenshots: saved as PNG" com.apple.screencapture type -string "png"
setting "Screenshots: windows without a drop shadow" com.apple.screencapture disable-shadow -bool true

# --- Security ------------------------------------------------------------------
setting "Screen saver: asks for your password" com.apple.screensaver askForPassword -int 1
setting "Screen saver: asks at once, with no grace period" com.apple.screensaver askForPasswordDelay -int 0

# --- Apply -------------------------------------------------------------------------
case "$mode" in
  dry) echo "macos-defaults: $same already set, $differ would change." ;;
  check) [ "$differ" -eq 0 ] || echo "macos-defaults: $differ of $((same + differ)) not set yet."
         [ "$differ" -eq 0 ] ;;
  write)
    if [ "$changed" -gt 0 ]; then
      killall Finder Dock SystemUIServer 2>/dev/null || true
      echo "macos-defaults: $changed changed, $same already set. Some settings need a logout."
    else
      echo "macos-defaults: nothing to change, $same already set."
    fi
    [ "$failed" -eq 0 ] ;;
esac
