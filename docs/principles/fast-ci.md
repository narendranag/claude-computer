# Fast CI

## What it means

CI runs only what a commit can affect. A change to notes does not run the code's tests, and a change to one pack does not wait for every other. "Green" has to stay trustworthy while it gets quicker, so a deploy still waits for CI to be green on that exact commit.

## Why

Checks that take long, or that run for changes they cannot affect, get skipped, bypassed or ignored. The product keeps them short in the open: a commit is compared with the last one that was green, not with its parent, so a green run vouches for everything up to it, and a commit after a red run still runs whatever the red one needed.

## How the product does it

- `lib/ci/ci-changes.sh` compares HEAD with the nearest ancestor that has a green `ci` run. If only notes or data changed, the code jobs are skipped and the Markdown check still runs. With nothing safe to compare against, everything runs. A repo says what counts as notes with `CI_SKIP` and `CI_KEEP`.
- `lib/ci/ci-green.sh <commit>` is the deploy gate: it exits 0 only if CI is green on that commit. The `just deploy` recipe of each web scaffold calls the scaffold's own copy.
- `lib/ci/shard.sh` deals the tests into four parallel shards, balanced by the seconds in `lib/ci/test-weights.txt`.
- Every CI file the product generates uses the same scripts: `new-app` scaffolds, `new-tool`, packs.
- `brains-audit` flags a brain whose CI runs everything on every push.
- The `pre-push` hook runs the checks that cover what you are pushing, so a broken push stops on your Mac.

The rule is in [`DEV-GUIDELINES.md`](../DEV-GUIDELINES.md), in the CI row.
