# Files over databases

## What it means

Everything you look at in claude-computer is a view over plain files that tools write. There is no database. Seven of those files are contracts: each has one writer, a version, a reader that never crashes on bad input, and a test with fixtures.

## Why

A file can be read by you, by Claude, by any script and by the console, and git versions it for free. If the console is not running, nothing is lost: every dashboard is still a file and every command still works. The pages own no data, so there is nothing to back up, migrate or fall out of step with the files. Dashboards were made files for the same reason: they open with a double-click, work offline and need no port.

## How the product does it

| File                    | Written by                      |
| ----------------------- | ------------------------------- |
| `brains.toml`           | `brains add`, or you            |
| `TASKS.md`              | the brain's session, or `tasks` |
| `.dashboard/state.json` | `dashboard`, and `questions`    |
| `summary/<name>.json`   | the job that owns it            |
| `machines/<host>.md`    | this Mac's session              |
| `notify.jsonl`          | `notify`, and only it           |

- `lib/contracts.py` reads each one and returns the data it could use plus a status: `ok`, `missing`, `stale`, `broken` or `newer`. "Not checked" is never a pass, and a missing summary is shown as missing, not as zero.
- Unknown keys are ignored, so a newer writer does not break an older reader. A version never changes shape.
- `tests/contracts.sh` holds the fixtures. `tasks check` and `dashboard check` validate a file by hand.

The formats are in [`CONTRACTS.md`](../CONTRACTS.md), and the console that reads them is in [`CONSOLE.md`](../CONSOLE.md).
