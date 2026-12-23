# CI

How CI, the deploy gate and the pre-push gate work in projects made with claude-computer. How tests are written, and which run where: [`TESTING.md`](TESTING.md).

**The principle:** check on the Mac, where it is free; use GitHub only for the short proof the deploy gate needs; run the full suite once, just before anything ships. A green run must always mean something. Which tests run at each point is the table in [`TESTING.md`, "Where tests run"](TESTING.md#where-tests-run).

**What is here.** `lib/ci/` holds the shared scripts this page describes (`ci-lib.sh`, `ci-changes.sh`, `ci-green.sh`, `test-change.sh`, `shard.sh`), `compose.sh`, which puts a project's CI files together for `new-app` and `ci-sync`, and `VERSION`, the current `CC_CI` (1). Every scaffold `new-app` makes is at that version: one job behind a `paths` filter, the test-change and Markdown steps first, no scheduled run, `.github/ci/config`, the scripts it needs, `.githooks/pre-push` with a `just pre-push` recipe, and `dependabot.yml`. The app-cloudflare scaffolds add `@critical` end-to-end tests in CI, the test budget, the full suite before every deploy (`scripts/e2e-deploy.sh`), `mutate-review` and the flaky report. `ci-sync` brings an existing project to the current version, `brains-audit` says which are behind, and `ci-check` watches Dependabot, flaky issues, skipped end-to-end deploys and Actions minutes. See [`templates/_shared/ci/`](../templates/_shared/ci/README.md) for how a scaffold's workflow is put together.

## The config

A project's CI tuning is one file, `.github/ci/config`: plain shell, assignments only. `lib/ci/ci-lib.sh` reads it, and so does every script here. A variable set in the environment beats the file, even set to the empty string, so a workflow step can override one for one run. With no file the defaults apply.

| Variable                                                                                      | What                                                                                                                                                                                                  |
| --------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `CC_CI`                                                                                       | The version of the shared CI files this project carries (`CC_CI=1`). `ci-sync` writes it.                                                                                                             |
| `CI_SKIP`                                                                                     | What is content: shell `case` globs, space separated, `*` crosses `/`. Default `*.md docs/*`.                                                                                                         |
| `CI_KEEP`                                                                                     | Code even when it matches `CI_SKIP`; it wins. Default `src/* public/* content/* test/* tests/* e2e/* lib/* bin/* scripts/*`.                                                                          |
| `CI_APP_DIR`                                                                                  | The folder that holds the app when it is not the repo root (`ci-sync --app-dir` writes it). Empty: the root.                                                                                          |
| `CI_MD_SKIP`                                                                                  | Notes the Markdown check leaves out (among `README.md`, `CLAUDE.md`, `TASKS.md`, `DECISIONS.md`), in CI and in the pre-push hook. `ci-sync` lists the ones that already failed Prettier. Empty: none. |
| `CORE_PATHS`                                                                                  | The paths a change must pass `mutate-review` for before it merges (auth, scope, keys, payments). Empty: none yet.                                                                                     |
| `STAGE`                                                                                       | Pins the repo's stage (`prototype`, `internal`, `hobby`, `pilot`, `production`) for `stage` and `mutate-review`, over its `stage-*` topic ([`STAGES.md`](STAGES.md)). Empty: the topic decides.       |
| `MUTATE_AT_<STAGE>`                                                                           | `off`, `advisory` or `core`: changes `mutate-review`'s policy at one stage, for example `MUTATE_AT_HOBBY=advisory`.                                                                                   |
| `TEST_BUDGET_UNIT_S`, `TEST_BUDGET_INTEGRATION_S`, `TEST_BUDGET_RUN_S`, `CI_INTEGRATION_GLOB` | The test time budgets (seconds per unit file, per integration file, for the whole run) and which files are integration tests. See [`TESTING.md`](TESTING.md).                                         |

A file that matches neither `CI_SKIP` nor `CI_KEEP` is code, so the safe error is a longer `CI_KEEP`, never a shorter one. Markdown that a build, a test, a command or a content collection reads is code: `CI_KEEP` names its folder.

## CI rules

1. **One workflow, named `ci`, in `.github/workflows/ci.yml`.** The deploy gate looks it up by that file.
2. **Push triggers on `main` only, plus `pull_request`, and `workflow_dispatch` for a run by hand,** so a pull request never runs twice. There is no scheduled run: a nightly run of an unchanged commit proves nothing the last run did not.
3. **Content never starts a run.** The workflow's `paths` filter excludes notes, docs and content, re-including any Markdown that code reads (`src/`, `test/`, `e2e/`, `content/` for sites). The filter and the config's `CI_SKIP` and `CI_KEEP` are one definition, and a test keeps them in agreement.
4. **Few jobs.**
   - Every job is billed rounded up to the minute and repeats its setup.
   - The default is one job. A second job (`@critical` end-to-end tests in WebKit, a separate lane) is added only when it runs in parallel and saves more than it costs.
   - Shard only a suite that stays over 5 minutes, balanced by measured time (`shard.sh`), with `fail-fast: false`.
5. **Expensive steps wait for cheap ones.** The test-change check runs first, as a step in the check job, so a changed test that arrived by a web edit is caught too. It needs `fetch-depth: 0` to see each commit's parent, and it is the real gate, since `--no-verify` and squash merges can bypass or merge trailers. Within the job, lint and typecheck come before the build, and the build before the browsers start.
6. **Cancel what is outdated.** A `concurrency` group cancels a run when a newer push arrives. On `main`, every commit keeps its run (the group includes `github.sha`).
7. **Every job has `timeout-minutes`:** 10 for the check, 15 for end-to-end tests. The default is 6 hours.
8. **Caches for everything that installs:** the pnpm store, uv, and Playwright browsers keyed by version. The system libraries a browser needs are installed only for the browsers that run.
9. **Failure leaves evidence.**
   - Playwright keeps a trace, a screenshot and a video only on failure.
   - `if: failure()` uploads `playwright-report/` and `test-results/`, kept 7 days.
   - The run also prints the flaky tests.
10. **No secrets in CI.** Tests run on local bindings, so Dependabot and fork pull requests pass the same way. `permissions:` is set explicitly (`contents: read`, `actions: read`); the web, ssr and site job adds `issues: write`, which GitHub grants a whole job and never one step, and hands the token to the one step that reports a flaky test.
11. **No required status checks** on a repository whose workflow can be skipped by paths: a skipped workflow reports nothing, so a required check waits forever. A repository that needs a required check keeps one job that always runs and gates the rest, as claude-computer's own repository does with its `changes` job (see [`TEMPLATE-DECISIONS.md`](TEMPLATE-DECISIONS.md)).
12. **The shared files are copies, versioned `CC_CI`, and applied with `ci-sync`.** A project's own tuning lives in `.github/ci/config`, which the sync never overwrites. `brains-audit` flags a project on an old version, or one whose CI runs every job on every push.
13. **Nothing CI runs calls a tool the runner lacks.** GitHub's Ubuntu runners have no ripgrep, and in `if rg …; then fail` a missing command reads as "no match", so the check passes in silence. Use `grep -E` in workflows and in the scripts they call, or check for the tool first and fail loudly. `tests/ci-shard.sh` fails on an `rg` call there.

## The deploy gate

1. **`just deploy` ships only `main`, clean and pushed:** `HEAD` must equal `origin/main` after a fetch, and the recipe passes `--clean` so an uncommitted tree is refused too.
2. **CI must vouch for `HEAD`.** `ci-green.sh` takes the nearest ancestor with a successful `ci` run on `main` (event `push` or `workflow_dispatch`, never a pull request's run), then diffs it against `HEAD`. If `HEAD` is that commit, or everything since is content, it passes; otherwise it refuses and prints the command for a fresh run (`gh workflow run ci.yml --ref main`). It does not need a green run on the exact commit, which is what lets a content-only commit, one that never started a run, ship. A `gh` that fails is not read as "no green run": the gate exits 3 and does not deploy on a guess.
3. **The full end-to-end suite runs at deploy, in deploy mode:**
   - a fresh server on its own port, never one already running;
   - `forbidOnly: true` (as everywhere; `.only` never runs);
   - workers set once for the machine;
   - one suite at a time per machine, under a lock.
4. **A passing full suite is stamped by commit and Playwright version,** so a retried deploy, or a content-only deploy since a stamped commit, does not rerun it.
5. **`--skip-e2e` is the owner's alone.** A Claude session never passes it, as with `--no-verify`. `ci-check` reports any production build deployed with the suite skipped.
6. **After the deploy, `just smoke` checks production:** `/api/health` and one real flow. A failure means a rollback (`wrangler rollback`), then the fix.

## The pre-push gate

1. **Every project with code has `.githooks/pre-push`.** `just setup` turns it on (`core.hooksPath`), and `brains-audit` checks that it is on.
2. **It checks what is pushed, not the working tree:** a clean worktree at the pushed commit, with `pnpm install --frozen-lockfile --offline`.
3. **It runs:**
   - lint;
   - whole-project typecheck;
   - the unit project, in full;
   - integration tests related to the changed files (`vitest related --run --passWithNoTests`, with `drizzle/*.sql` and `wrangler.jsonc` in `forceRerunTriggers`). Above a set number of related files, those are left to CI;
   - Markdown lint;
   - the content schema check for sites;
   - the test-change check: a commit that modifies or deletes lines in existing tests, snapshots or test config, or adds a skip, needs a `Test-change: <why>` trailer ([`TESTING.md`](TESTING.md#order-and-honesty)). `lib/ci/test-change.sh` checks each commit in the push against its own diff; a new branch is compared with its merge-base on `origin/main`.
4. **It has a 30-second budget.** Whatever does not fit is left to CI, and the hook says so. The recipe runs through `heavy --` when `heavy` is on the PATH and `CI` is unset ([`TESTING.md`](TESTING.md#speed-and-reliability)), so a wait for the machine counts against the budget.
5. **A refused push is a failure to fix.** Never `--no-verify`.
6. **Commits that do not pass through the Mac** (Dependabot merges, web edits, a Worker writing through the GitHub API, a scheduled publish) get no pre-push. A project that receives content that way keeps a small path-filtered content build on GitHub.

## Bringing a project up to date

`ci-sync <repo>` writes the current shared files into an existing project, from the same parts `new-app` uses (`lib/ci/compose.sh`). It reads the stack from the project, or takes `--type`; it never commits or deletes, `--dry-run` writes nothing, and `--json` is for a script. `brains-audit` says which projects are behind `lib/ci/VERSION`, and what to run.

- **Replaced:** `.github/ci/ci-lib.sh`, `test-change.sh` (and `ci-green.sh` for `web`, `ssr` and `site`), `.githooks/pre-push`, and the workflow when it is one `ci-sync` or `new-app` wrote: its first line says so. Take that line out and the workflow is yours. A workflow the 1.0.0 `new-app` wrote has no such line; it is recognised when it matches that scaffold byte for byte, and replaced.
- **Beside, never over:** any other workflow, and a `dependabot.yml` that differs, get the new one as `<file>.cc-ci-new` and a line in the report saying what yours has that the new one does not (an extra job, a schedule, or edited jobs under a 1.0.0 head). Merge by hand. An older `.github/ci/ci-changes.sh` is named as no longer used, and stays.
- **The config is yours.** A missing `.github/ci/config` is made, with the stack's `CI_SKIP` and `CI_KEEP` (the old workflow's, when it carried its own). An existing one keeps every byte but its `CC_CI=` line; only a line it lacks is added, when there is something to say (`CI_APP_DIR`, `CI_MD_SKIP`). The workflow's `paths` filter is made from whatever the config holds.
- **Markdown:** the notes are checked with Prettier. Those that already fail go in `CI_MD_SKIP`, so an old note does not refuse the first push; format one and take it off the list. Without Prettier here nothing is checked and nothing is left out, and the report says so.
- **An app in a subfolder:** `ci-sync <repo> --app-dir <dir>`, the first time only; the folder is remembered as `CI_APP_DIR` in the config, and a flag that disagrees with it is refused. `.github/` and `.githooks/` stay at the root. The app's own `scripts/test_budget.py` (`cli`) goes in `<dir>/scripts/`; a copy at the root is named, never deleted. The workflow runs its steps in `<dir>` (`defaults.run.working-directory`), except the test-change and Markdown checks, which read the repo's history and notes at the root. The pre-push hook installs and runs `just pre-push` in `<dir>`. Dependabot watches `<dir>`. A new config gets `CI_SKIP='*'` and `CI_KEEP='<dir>/* scripts/* .github/*'`: everything outside the app is content. The app's justfile calls `../.github/ci/ci-green.sh --clean` first in `deploy`.
- **The Node version:** the workflow reads it from the app's `mise.toml` (`node-version-file`), the file `mise` reads on your Mac. An app without one gets the scaffold's, which pins Node 26; one already there is never changed, so pin an older Node there if the app needs it.
- **Not `test/`.** `ci-sync` replaces `scripts/mutate-review.sh` but never touches `test/`, `vitest.mutate.config.ts` or the `justfile`. A web or ssr app made before 1.2.0 needs the isolated-run fix copied from the scaffold by hand: `disposeShared` in `test/support.ts`, the `TEST_ISOLATED` `afterAll` in `test/setup.ts`, `maxWorkers: 2` and `env: { TEST_ISOLATED: "1" }` in `vitest.mutate.config.ts`, and `mutate-review *args:` in the `justfile` so `--full` and `--anyway` pass through. Until then the script warns at the start, and its watchdog stops a run that leaks `workerd`.

After a run it prints the commands that undo it: `git checkout` for the files it changed, `git clean` for the ones it made. A run needs a clean tree (or `--dry-run`) so those commands are enough.

## Decided

1. **Content that lands off the Mac keeps a small GitHub build.** A project that receives content commits on GitHub (a scheduled publish, web edits) keeps one path-filtered job that builds and deploys that content. Everything else follows the rules above.
2. **No self-hosted runners.** CI runs on GitHub's hosted runners only. The savings come from running less, not from running it elsewhere.

## Dependencies

1. **Dependabot is on for every code project:** alerts, security-fix pull requests, and on by default for new repositories.
2. **Every scaffold has a `dependabot.yml`:**
   - GitHub Actions, grouped, weekly;
   - app packages monthly, minor and patch grouped into one `chore(deps)` pull request;
   - security updates in their own group (`applies-to: security-updates`);
   - a 7-day cooldown on version updates.
3. **Pinned tools are ignored by the bot:** `@playwright/test` and `playwright` are pinned to one version across projects, since each version wants its own browser build, and bumped on purpose.
4. **A bot pull request is a pull request.** It runs the pull request lane, you merge it, and the full suite runs on the Mac at the next deploy.
5. **`ci-check` reports:**
   - open high and critical alerts;
   - Dependabot pull requests open longer than two weeks;
   - projects whose `main` holds a security fix that production has not deployed.

## Measuring

1. **CI minutes are watched, not guessed:** `ci-check` reports billed minutes per project each week. That needs the `user` scope on `gh`, which is your login step.
2. **A change to CI is measured before and after** on a real project, for a code push, a content push and three quick pushes.
3. **The suite's slowest files and its flaky tests** are printed on every run and reviewed in `/review`.
