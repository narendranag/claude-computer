# The map is a contract

## What it means

Each Mac has one file, `machines/<host>.md` in your instance, that says what is installed, running, listening and scheduled on it. The file is a promise about the machine, and a tool checks the promise. When the two disagree, that is a bug in one of them, and you fix it in the same session.

## Why

A coding assistant that sees one repo guesses at the machine around it. Written down once, in a file that is kept true, the same facts start every session from a true picture instead. A rule such as "keep the map current" is only a hope in a `CLAUDE.md`; a check that fails is a fact.

## How the product does it

- `claude-computer setup` writes the first version from a read-only look at the Mac.
- `map-check` diffs each section marked `(checked)` against reality: Homebrew packages, VS Code extensions, launchd jobs, listening ports, the ripgrep configuration, Claude's settings and the secrets recipients. It then runs `security-check`. "Missing" means recorded but absent; "unrecorded" means present but not written down. Either is drift.
- After any change to the machine (an install, a service, a port, a scheduled job, a key), Claude updates the file in the same session. This is one of the working rules in `claude/RULES.md`.
- `map-check` writes `summary/map-check.json`, which the console's This Mac page reads. A section that could not be checked is shown as not checked, never as zero.
- With the fleet pack, `map-check --probe` checks another machine's record against a read-only `fleet-probe`, and each record still has exactly one writer.

See [`CONTRACTS.md`](../CONTRACTS.md) for the machine record's format.
