# My claude-computer instance

The private repo behind my Macs: each machine's record, the encrypted secrets store, my settings overlay, the list of my brains and the tasks and decisions about the setup itself. `CLAUDE.md` says what each file is.

- **Private.** Keep this repo private; `claude-computer setup` makes it that way.
- **Secrets.** Only the sops-encrypted store is committed; `.env` files are ignored.
- **Check the brains.** `brains-audit` reads every brain in `brains.toml`, and this one, against the brain standard in `docs/DEV-GUIDELINES.md`.
