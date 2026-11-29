---
description: Set this Mac up (or finish setting it up) with claude-computer setup, then walk through what only you can do
argument-hint: "[--no-dotfiles] [--no-remote] [--repo OWNER/NAME] [--host NAME] [--packages yes|no|check]"
---

Run `claude-computer setup --non-interactive $ARGUMENTS`. It makes your instance (or adopts the one you have), and does everything a script can: the private repo, a check of the Homebrew packages, `setup-tools.sh` and the macOS settings (it reports, installs nothing), the age key and store, this Mac's map, the dotfiles, settings, Claude's plugin, a check of the map, a commit and `claude-computer doctor`. It is safe to run again, and it never touches a folder at `~/claude-computer` that is not a 1.0 instance: if it refuses, tell me why, and stop.

Read its output to me in two lines, then go through the **Needs you** list one item at a time, in order. For each: say what it is and why in a sentence, give the exact command, and wait until I say it is done. Then run `claude-computer setup --non-interactive` again and check that the item is gone before the next one.

- **Sign-ins, the paper backup key, `secrets set`, `secrets admit`, `gh auth login`**: I run these in a terminal of my own. Never run them for me, never ask me to paste a key or a password into this conversation, and never decrypt anything.
- **FileVault and the firewall**: I turn them on in System Settings; you only check afterwards.
- **Packages**: setup only checks them and puts what is outstanding on the list. Tell me in a few words what is missing (the core Brewfile, what `setup-tools.sh` would install, the macOS settings it would change: `macos-defaults.sh --dry-run` lists them), and ask me about each. Only after my yes, run `claude-computer setup --non-interactive --packages yes`. It never installs `Brewfile.extras`: that is offered in a terminal, so say it is there and leave it to me.
- **`~/.gitconfig`**: ask me for my name and email, then copy `dotfiles/gitconfig` from `~/.local/share/claude-computer/current/` to `~/.gitconfig` with `{{git_name}}` and `{{git_email}}` filled in. Never overwrite one that exists.
- **Brain suggestions**: setup lists the folders with a `CLAUDE.md` and adds none. Ask me which to add, then append one `[[brain]]` table each to `brains.toml` in the instance (see the comment at its top for the shape), and commit it as `[<host>] brains: …`.
- **`map-check` drift**: show me what it lists, and fix the Mac or `machines/<host>.md` together, in this session.

When the list is empty, or I stop, say what is left. A change to Claude's plugin or settings applies after I restart Claude Code (or run `/reload-plugins`).

Not part of setup: Tailscale and other optional accounts; those come as packs (the fleet pack for Tailscale) and as separate jobs.
