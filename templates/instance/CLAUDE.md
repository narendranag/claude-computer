# This instance

This folder is your own copy of claude-computer's data: the map of each Mac, your secrets store, your settings overlay, your projects ("brains") and the decisions and tasks that belong to the setup itself. The product (tools, rules, the `operator` plugin) is installed separately and updated with `claude-computer update`; never edit it, and keep your own tools in `bin/` and your own skills in `skills/` here. `new-tool <name>` makes a tool with its test, and `claude-computer tools` lists the product's and yours.

- `machines/<host>.md` — what this Mac has installed, running and scheduled; `map-check` compares it with reality.
- `secrets/secrets.yaml` — the sops-encrypted store; scripts read it through `secrets`, nobody prints a value.
- `settings.overlay.json` — your Claude Code rules and preferences; `settings-build` merges it with the product's base.
- `brains.toml` — the projects Claude knows about; `packs.toml` — the packs you turned on; `instance.toml` — this instance's own values.
- `TASKS.md` and `DECISIONS.md` — work and decisions about the setup itself.

After changing this Mac (an install, a service, a scheduled job), update its file in `machines/` in the same session.
