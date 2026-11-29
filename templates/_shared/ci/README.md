# CI that runs only what a commit can affect

Every scaffold's CI uses the two scripts in [`lib/ci/`](../../../lib/ci/): they are the standard, and a project copies them rather than reinventing the rule. They are written to work in any repo.

- `ci-changes.sh` decides, in the workflow's first job, whether the code jobs need to run.
- `ci-green.sh` is the deploy gate: it exits 0 only if the `ci` workflow is green on an exact commit.

## The rule

1. A `changes` job compares `HEAD` with the nearest earlier commit on the branch that already has a green `ci` run and is an ancestor of `HEAD` (not just the parent). A green run therefore vouches for everything up to its commit, even when a red run sits in between.
2. If every file that changed since is notes or data, the code jobs are skipped and only a Markdown check runs.
3. If there is no green ancestor, `HEAD` itself is already green, `gh` fails, or the run is scheduled or started by hand, everything runs.
4. A deploy runs `ci-green.sh` and refuses unless CI is green on that exact commit. A skipped job leaves the run green, which is why the workflow does not use `paths-ignore`: that would create no run at all, and the gate could not tell "nothing to check" from "not checked".
5. Two glob lists say what is notes. `CI_SKIP` is notes or data; `CI_KEEP` is code even when it matches `CI_SKIP`, and wins. Markdown that a build, a test, a command or a content collection reads is code, so a repo that does that narrows `CI_SKIP`.

## What a scaffold needs

1. The two scripts under `lib/ci/` (copied from this repo, `chmod +x`), and `tests/ci-changes.sh` if the project wants the same coverage.
2. In `.github/workflows/ci.yml`: `permissions: { contents: read, actions: read }`; a `changes` job with `actions/checkout` at `fetch-depth: 0` that runs `lib/ci/ci-changes.sh` with `GH_TOKEN`, `EVENT`, `BRANCH`, and the project's `CI_SKIP` and `CI_KEEP` in `env:`, exposing `code` as a job output; and `needs: changes` plus `if: needs.changes.outputs.code == 'true'` on every lint, test and build job.
3. A `docs` job that always runs a pinned Markdown check (for example `npx prettier@<version> --check` over the project's notes), with no `needs`.
4. A deploy recipe whose first line is `lib/ci/ci-green.sh` (add `--clean` to refuse an uncommitted tree).
5. `CI_KEEP` set for the project's real layout. The defaults cover `src`, `public`, `content`, `test`, `tests`, `e2e`, `lib`, `bin` and `scripts`; a stack with source elsewhere lists it. Anything that matches neither list counts as code, so the safe error is a longer `CI_KEEP`, never a shorter one.

Extra lanes work the same way: a second glob pair, a second output in the loop at the bottom of `ci-changes.sh`, and a second `needs`/`if` on the jobs it gates.
