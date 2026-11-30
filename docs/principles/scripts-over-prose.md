# Scripts over prose

## What it means

If a step is deterministic, it is a script with a name, a `--help` and an exit code. It is not a paragraph in a prompt, a rule in a `CLAUDE.md` or a line in a README that Claude is asked to follow. Judgement stays in conversation; everything that has one right answer is run.

## Why

A paragraph asking Claude to do something deterministic is a hope, and a script is a fact: it runs the same way each time, costs no context until it is used, and fails with a code that a slash command, a hook or a scheduled job can react to. The contribution rules say the same thing the other way round: a pull request that adds such a paragraph is asked to add a script instead.

## How the product does it

- Slash commands orchestrate tools and never reimplement them. `/bye` runs `bye-check`; `/setup` runs `claude-computer setup`.
- Every tool answers `--help`, takes `--json` where an agent reads the result back, and uses the shared exit codes: 0 ok, 1 a problem found, 2 usage, 3 a dependency is missing, 4 locked, 5 not configured, 75 try later. A check that could not run says "not checked" and never exits as a pass.
- `new-tool <name>` makes a one-file tool of your own with its test, in your instance's `bin/`. The `cli-tool` skill is the same contract for Claude.
- `claude-computer tools` lists every tool and what it is for; [`docs/TOOLS.md`](../TOOLS.md) is the product's list, and `tests/tools-list.sh` fails when a tool has no `--help` or the list is out of date.

The contract is in [`DEV-GUIDELINES.md`](../DEV-GUIDELINES.md), under "CLI tools".
