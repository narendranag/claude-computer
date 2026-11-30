# Packs, not features

## What it means

The core is what one Mac needs in its first hour. Everything else is an opt-in pack: a folder in the release with its own tools, Claude skills, scheduled jobs and tests, off until you turn it on and removable the same way.

## Why

Every capability you do not use is a cost: a Homebrew package, a secret to set, a job on a timer, a skill description in Claude's context. Keeping them out of the core means the first hour stays short, and a stranger on one Mac is never asked for a Cloudflare token or a Telegram bot. The decision log made the same choice for tools earlier: a wrapper in `bin/` costs one line of context until it runs, and an MCP server's schemas ride along in every session.

## How the product does it

- `claude-computer pack list` shows every pack in your release; `pack add NAME` checks what it needs, links its tools next to the core's, enables its plugin (`operator-NAME`) and installs its jobs. `pack remove NAME` reverses each step, and `pack doctor` checks them.
- What a pack needs is in its `PACK.toml`: other packs, Homebrew packages, secrets as `name.field`, and accounts in plain words. A missing secret is named with the `secrets set` command for you to run. It is never set for you.
- A pack's tools follow the same contract as the core's, and its tests are in `packs/<name>/tests/`, run by CI with the core's.
- Nothing is on by default. Your choices are one line in `packs.toml`.

The format and the packs are in [`PACKS.md`](../PACKS.md).
