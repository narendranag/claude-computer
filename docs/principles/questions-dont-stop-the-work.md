# Questions don't stop the work

## What it means

When Claude needs a decision, it writes the question down with a proposed default and carries on with whatever does not depend on the answer. You end each question one of four ways: answer it, accept the default, park it or drop it. Time passing is never an answer.

## Why

A session that stops to ask wastes the hour you are away from the keyboard, and a session that guesses silently takes decisions that are yours. A question on a page, with a default beside it, avoids both: the work continues, and the decision waits for you in one place you can read at a glance.

## How the product does it

- `dashboard question <id> "<text>" --default "<default>"` puts it on the brain's dashboard, `.dashboard/state.json`. `--applied` records a default that was safe, reversible and within Claude's authority. `--hold` marks one that waits for you: anything that publishes, spends money, deletes, touches credentials or sets policy.
- `questions list` shows every open question across your brains. `questions answer`, `accept`, `park` and `drop` end them; `reopen` takes an ending back until the session has read it.
- The console's Home page lists them under "Waiting on you", with a button for each ending.
- The next session learns what you decided. The SessionStart hook prints one line when there are endings it has not acknowledged, and `questions inbox`, then `questions inbox --ack`, hands them over.
- A status question is not a stop: Claude answers it briefly and keeps going.

The rule is in `claude/RULES.md`, under "Questions don't stop the work".
