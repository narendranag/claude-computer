# One committer per repo

## What it means

In a repo that several sessions or brains touch, only one session commits and pushes. Any other session edits the files it must and tells that one what changed and why. For parallel work on one repo, each session gets its own worktree: one session per working tree, never two.

## Why

Two writers produce conflicts and, worse, silent overwrites. The decision log shows the pattern in two places: a notes repo that a plugin commits to on a timer while Claude commits after each job gets two writers and merge conflicts, so the plugin was set to commit by hand; and a folder of git repos synced two ways can corrupt a `.git` when two machines write it, which is why no sync tool touches working folders.

## How the product does it

- The working rules in `claude/RULES.md` say it: don't commit, push, stash or reset in a repo another session owns. Commits are small, single-purpose and conventional.
- `wt <branch>` makes a worktree at `../<repo>.wt/<branch>` and starts a session in it.
- `session-open DIR "BRIEF"` opens a session in a folder, and refuses when Claude already runs there.
- Every file the console reads has one writer ([`CONTRACTS.md`](../CONTRACTS.md)): `notify.jsonl` is written by `notify` alone, `machines/<host>.md` by that Mac's session. With the fleet pack, a record about another machine has one writer too.
- The Stop hook commits and pushes only the instance's own records: `machines/`, `DECISIONS.md` and the secrets store when every value in it is encrypted.
- Scripted commits and pushes refuse a repo that is public, or whose visibility they cannot read (`cc_refuse_public_repo`).
