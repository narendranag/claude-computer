# Fast CI

## What it means

CI runs only what a commit can affect. A change to notes does not run the code's tests, and a change to one pack does not wait for every other. "Green" has to stay trustworthy while it gets quicker, so a deploy still needs CI to vouch for what ships.

## Why

Checks that take long, or that run for changes they cannot affect, get skipped, bypassed or ignored. The product keeps them short in the open: a commit is compared with the last one that was green, not with its parent, so a green run vouches for everything up to it, and a commit after a red run still runs whatever the red one needed. A change to notes starts no run at all, and the deploy gate does not need one.

## How the product does it

- A workflow's `paths` filter keeps content (notes, docs) from starting a run. `.github/ci/config` (`CI_SKIP` and `CI_KEEP`, read by `lib/ci/ci-lib.sh`) is the one definition of content that the filter, the scripts and the deploy gate share.
- A scaffold is one job behind that filter: no `changes` job, no scheduled run. `new-app` makes the filter from the same `CI_SKIP` and `CI_KEEP` it writes to the config, and a test keeps the two in agreement.
- `lib/ci/ci-changes.sh` is for a workflow that cannot use a filter, such as an instance's: it compares HEAD with the nearest ancestor that has a green `ci` run, and skips the code jobs when only content changed. With nothing safe to compare against, everything runs.
- `lib/ci/ci-green.sh` is the deploy gate. It takes the nearest ancestor of HEAD with a green `push` or by-hand run of `ci` on `main`, and passes if everything since is content; otherwise it prints the command for a fresh run. Where `new-app` copies it, `just deploy` calls the copy.
- `lib/ci/test-change.sh` fails a commit that changes or deletes lines in an existing test, or adds a skip, without a `Test-change:` trailer.
- This repository itself has no workflow on GitHub: its tests run on a contributor's Mac, the `pre-push` hook runs the ones a push can affect, and `lib/ci/shard.sh` lists them, whole or in shards balanced by the seconds in `lib/ci/test-weights.txt`.
- Every CI file the product generates uses the same scripts: `new-app` scaffolds, `new-tool`, packs.
- `brains-audit` flags a brain whose CI runs everything on every push, and reports each project's `CC_CI` version.
- The `pre-push` hook runs the checks that cover what you are pushing, so a broken push stops on your Mac.

The standard is [`CI.md`](../CI.md); the short form is in [`DEV-GUIDELINES.md`](../DEV-GUIDELINES.md), in the CI row.
