# CI that runs only what a commit can affect

Every scaffold's CI uses the two scripts in [`lib/ci/`](../../../lib/ci/): they are the standard, and a project copies them rather than reinventing the rule. They are written to work in any repo. `new-app` does the copying.

- `ci-changes.sh` decides, in the workflow's first job, whether the code jobs need to run.
- `ci-green.sh` is the deploy gate: it exits 0 only if the `ci` workflow is green on an exact commit.

## The rule

1. A `changes` job compares `HEAD` with the nearest earlier commit on the branch that already has a green `ci` run and is an ancestor of `HEAD` (not just the parent). A green run therefore vouches for everything up to its commit, even when a red run sits in between.
2. If every file that changed since is notes or data, the code jobs are skipped and only a Markdown check runs.
3. If there is no green ancestor, `HEAD` itself is already green, `gh` fails, or the run is scheduled or started by hand, everything runs.
4. A deploy runs `ci-green.sh` and refuses unless CI is green on that exact commit. A skipped job leaves the run green, which is why the workflow does not use `paths-ignore`: that would create no run at all, and the gate could not tell "nothing to check" from "not checked".
5. Two glob lists say what is notes. `CI_SKIP` is notes or data; `CI_KEEP` is code even when it matches `CI_SKIP`, and wins. Markdown that a build, a test, a command or a content collection reads is code, so a repo that does that narrows `CI_SKIP`.

## What a scaffold gets

`new-app` builds each scaffold's `.github/workflows/ci.yml` from the parts here, so the rule is written once:

- `head.yml` is the workflow's top: the triggers (every push, pull requests, a nightly run, by hand), `permissions: { contents: read, actions: read }`, the `changes` job and the `docs` job. `new-app` fills `__CI_SKIP__` and `__CI_KEEP__` for the stack.
- `jobs-<target>.yml` (`cli` here; `web`, `ssr` and `site` in `packs/app-cloudflare/templates/ci/`; `mobile` and `desktop` in `packs/app-native/templates/ci/`, which `new-app` reads for those five) is that stack's code jobs. Each has `needs: changes` and `if: needs.changes.outputs.code == 'true'`; the `docs` job has neither, so the Markdown check runs on every push.
- `githooks/pre-commit` is the gitleaks scan, copied to `.githooks/pre-commit` with `core.hooksPath` set.

The scripts are copied from [`lib/ci/`](../../../lib/ci/) to `.github/ci/` in the new repo (`chmod +x`), never kept in `templates/`, so a scaffold stands alone and always gets the current version. `ci-green.sh` is copied only where there is a deploy: the `web`, `ssr` and `site` targets' `just deploy` starts with `.github/ci/ci-green.sh --clean`.

`CI_KEEP` per stack lists the folders that hold code. The defaults cover `src`, `public`, `content`, `test`, `tests`, `e2e`, `lib`, `bin` and `scripts`; a stack with source elsewhere lists it (`app`, `components` and `hooks` for Expo, `src-tauri` for Tauri). Anything that matches neither list counts as code, so the safe error is a longer `CI_KEEP`, never a shorter one.

## What another project needs

A repo that does not come from `new-app` does the same by hand:

1. The two scripts from `lib/ci/` (copied, `chmod +x`), and `tests/ci-changes.sh` if the project wants the same coverage.
2. A `changes` job with `actions/checkout` at `fetch-depth: 0` that runs `ci-changes.sh` with `GH_TOKEN`, `EVENT`, `BRANCH`, and the project's `CI_SKIP` and `CI_KEEP` in `env:`, exposing `code` as a job output; and `needs: changes` plus `if: needs.changes.outputs.code == 'true'` on every lint, test and build job.
3. A `docs` job that always runs a pinned Markdown check (for example `npx prettier@<version> --check` over the project's notes), with no `needs`.
4. A deploy recipe whose first line is `ci-green.sh` (add `--clean` to refuse an uncommitted tree).

Extra lanes work the same way: a second glob pair, a second output in the loop at the bottom of `ci-changes.sh`, and a second `needs`/`if` on the jobs it gates.
