---
description: Add another machine to the fleet — probe it read-only, list it, write its record
argument-hint: "<host> <what it is for> [ssh alias]"
---

Add the machine: $ARGUMENTS

Follow the `fleet` skill's rules. Do these in order, and stop at the first thing that needs me.

1. Work out the host name, what the machine is for, and the ssh alias. If I gave no alias, it is the host name. Check `~/.ssh/config` has a `Host` entry for the alias with its `User`; if it does not, stop and tell me what the entry needs. Never guess a user and never write `user@`.
2. Run `fleet list` to see whether it is already listed. If it is, say so and offer `fleet check <host>` instead.
3. Run `fleet add <host> --role "<what it is for>" --ssh <alias> --dry-run`. It probes the machine, which only reads. If it exits 75, the machine could not be reached: tell me and stop. If it asks for a login, that is mine to do.
4. Show me what it would write. After I say yes, run it again without `--dry-run`.
5. Read `machines/<host>.md` it wrote and the row in `docs/FLEET.md`. Tell me what to review: the role, the jobs and ports that were recorded, and what the probe cannot see (Homebrew, settings, secrets).
6. Run `fleet check <host>`. Report drift (there should be none right after a probe), and what was not checked.
7. If this session is the one that commits in the instance, commit `docs/FLEET.md` and `machines/<host>.md` as `[<this host>] add <host> to the fleet`; otherwise tell the committing session which two files changed and why.
