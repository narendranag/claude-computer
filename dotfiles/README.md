# dotfiles

Linked by `claude-computer setup` from the current release (a link into `~/.local/share/claude-computer/current/dotfiles/`, so an update moves them), unless you pass `--no-dotfiles`. Existing files are moved to `<name>.backup-<date>` first.

| File here          | Linked to                                                                                                               |
| ------------------ | ----------------------------------------------------------------------------------------------------------------------- |
| `zshrc`            | `~/.zshrc`                                                                                                              |
| `zshenv`           | `~/.zshenv` — read by every zsh, not only interactive ones; sets `RIPGREP_CONFIG_PATH`                                  |
| `ripgreprc`        | `~/.config/ripgrep/ripgreprc` — caps the length of each line `rg` prints                                                |
| `starship.toml`    | `~/.config/starship.toml`                                                                                               |
| `ghostty.config`   | `~/.config/ghostty/config.ghostty` (current name; plain `config` still loads)                                           |
| `herdr.toml`       | `~/.config/herdr/config.toml` — the agent workspace every Ghostty window opens into                                     |
| `gitconfig`        | `~/.gitconfig` — **copied by you**, not linked: fill `{{git_name}}` and `{{git_email}}` (setup asks when there is none) |
| `gitignore_global` | `~/.gitignore_global` (the `excludesfile` in `gitconfig`)                                                               |
| `editorconfig`     | `~/.editorconfig`                                                                                                       |

Machine-specific shell settings go in `~/.zshrc.local`, which `zshrc` sources and which is never committed.
