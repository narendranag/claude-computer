# Brewfile — the core: what one Mac needs in its first hour. `claude-computer setup` checks it and asks before installing.
# Install: brew bundle --file Brewfile   ·   Check: brew bundle check --file Brewfile
# Optional apps and tools for your taste are in Brewfile.extras, which setup offers separately; what a pack
# needs is in that pack's PACK.toml (`claude-computer pack add NAME` offers it). Tailscale is for connecting more
# than one machine: the fleet pack. Anything installed beyond the layers you use goes in machines/<host>.md,
# or map-check reports drift. Sections say who a tool is for: the setup, Claude, or you at the terminal.

# --- Needed by the setup itself ---------------------------------------------
brew "gh"
brew "age"                              # one key per machine for the secrets store
brew "sops"                             # secrets/secrets.yaml: names in clear, values encrypted
brew "gitleaks"                         # pre-commit secret scan
brew "jq"                               # every hook parses its input with it
brew "coreutils"                        # gtimeout, used by the session-start and stop hooks

# --- Claude uses these from its shell ---------------------------------------
brew "ripgrep"                          # text search; dotfiles/ripgreprc caps line length
brew "fd"                               # files by name; reads .gitignore and .ignore
brew "ast-grep"                         # structural code search: matches syntax, not text
brew "yq"                               # jq for YAML; `secrets` reads the store's names with it
brew "shellcheck"                       # lint for every bash script, including Claude's
brew "just"                             # one name per project task: `just --list`
brew "tree"                             # a directory's layout in one call
brew "pandoc"                           # `docs-build` turns a project's Markdown into its docs page
brew "pyright"                          # the language server for the pyright-lsp plugin the settings enable
brew "typescript-language-server"      # the same for the typescript-lsp plugin (brings typescript)

# --- Runtimes: one version manager ------------------------------------------
brew "mise"                             # Python + Node versions (setup-tools.sh)
brew "uv"                               # Python packages and scripts
brew "pnpm"                             # JS packages

# --- The terminal the dotfiles set up ---------------------------------------
cask "ghostty"                          # dotfiles/ghostty.config
cask "font-meslo-lg-nerd-font"          # the font that config names
brew "herdr"                            # agent workspaces: every Ghostty window attaches to one session
brew "starship"                         # prompt (dotfiles/starship.toml)
brew "zsh-autosuggestions"
brew "zsh-syntax-highlighting"
brew "direnv"                           # loads a project's .envrc when you cd in
brew "git-delta"                        # git's pager in dotfiles/gitconfig; plain when piped

# --- Claude Code ------------------------------------------------------------
cask "claude-code"                      # installed in Phase 1; listed so rebuilds match
