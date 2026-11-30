# Nothing is lost between sessions

## What it means

Claude's memory ends with the conversation, so everything the next session needs is written to a file before this one ends: the next concrete step, the decisions, the open questions, the state of the machine. A new session, or the same one after a compaction, picks up from the files and not from anyone's recollection.

## Why

Sessions are killed far more often than they are exited, and a long conversation is summarised and loses detail. The decision log says it plainly for the Stop hook: it commits at the end of every turn, "not only at session end".

## How the product does it

- `TASKS.md` in each brain has `## Now`, `## Next`, `## Later` and `## Done`. The first line under `## Now` is `- [ ] **Resume here:** <the next concrete step, with file paths>`, and "later" always means a line under `## Later`.
- `/bye` closes a session: it records tasks and decisions, updates the machine file if the Mac changed, commits and pushes where the brain's rules allow, and runs `bye-check` until it is clean. `bye-check` lists uncommitted changes, unpushed commits, stashes, branches with no upstream and a missing Resume line, in the repo and in every repo nested in it.
- After a compaction, the plugin's `compact-restore` hook prints the Resume line, the open questions and `## Now` into the fresh context.
- At the start of every session the SessionStart hook pulls the instance and reports the state of the secrets store; at the end of every turn the Stop hook commits and pushes the machine files and `DECISIONS.md`.
- `dashboard` keeps a long task's state in `.dashboard/`, and `notify` logs a message before it delivers it.
