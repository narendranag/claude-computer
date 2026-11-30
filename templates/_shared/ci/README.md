# CI for the scaffolds

The standard is [`docs/CI.md`](../../../docs/CI.md): one workflow behind a `paths` filter so content never starts a run, one job by default, no scheduled run, and a deploy gate that vouches from the nearest green run on `main`. The shared scripts it describes are in [`lib/ci/`](../../../lib/ci/): `ci-lib.sh` reads the project's `.github/ci/config`, `ci-changes.sh` decides which jobs a commit needs, `ci-green.sh` is the deploy gate and `test-change.sh` checks the `Test-change:` trailer.

**The scaffolds have not moved yet.** The files in this folder still build the earlier model, and the scaffolds move to the standard in the next change. Until then `new-app` generates a workflow with a `changes` job and a nightly run, which is not what `docs/CI.md` says, and the scripts it copies are the ones in `lib/ci/` before that change. The next change replaces `head.yml`, the `jobs-*.yml` files and the copying in `new-app`, and this page with them.

## What is here today

`new-app` builds each scaffold's `.github/workflows/ci.yml` from these parts:

- `head.yml` is the workflow's top: the triggers (every push, pull requests, a nightly run, by hand), `permissions: { contents: read, actions: read }`, the `changes` job and the `docs` job. `new-app` fills `__CI_SKIP__` and `__CI_KEEP__` for the stack.
- `jobs-<target>.yml` (`cli` here; `web`, `ssr` and `site` in `packs/app-cloudflare/templates/ci/`; `mobile` and `desktop` in `packs/app-native/templates/ci/`, which `new-app` reads for those five) is that stack's code jobs. Each has `needs: changes` and `if: needs.changes.outputs.code == 'true'`; the `docs` job has neither, so the Markdown check runs on every push.
- `githooks/pre-commit` is the gitleaks scan, copied to `.githooks/pre-commit` with `core.hooksPath` set.

`new-app` copies `ci-changes.sh` (and `ci-green.sh`, where there is a `just deploy`) from `lib/ci/` into `.github/ci/` in the new repository, so a scaffold stands alone. Both scripts now read `ci-lib.sh` from their own folder, and a scaffold copy has none, so a scaffold made before the next change cannot run them. That is the first thing the next change fixes.

## What another project does by hand

A project that does not come from `new-app` follows `docs/CI.md`. In short: copy `lib/ci/ci-lib.sh` and the scripts it needs into `.github/ci/`, put `CC_CI`, `CI_SKIP` and `CI_KEEP` in `.github/ci/config`, give the workflow a `paths` filter that says the same as that file, and start the deploy recipe with `.github/ci/ci-green.sh --clean`. A workflow with lanes, or one that cannot use a `paths` filter because it has a required check, keeps a `changes` job that runs `ci-changes.sh`.
