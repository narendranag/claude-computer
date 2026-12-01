# Testing

How projects made with claude-computer write and run their tests. This document is the source. The `testing` skill is built from it for agents to load; if the two disagree, this document wins and the skill is rebuilt. To change the rules, change this document first, then the skill, then the `built_from_sha256` in the skill's front matter (`shasum -a 256 docs/TESTING.md`); `tests/skills.sh` fails until the hash matches. How CI and the gates run the tests: [`CI.md`](CI.md).

**The principle:** tests check behaviour against the real thing, cover the edges, and would fail if the code were wrong. The cheap ones run on every push; the full suite runs once, just before anything ships. A changed test is always visible, and someone other than its author reads why.

## Layers

1. **Five kinds of test, each with one job, kept in separate projects** so each has its own budget and its own place to run:
   - **unit:** pure logic in Node, no bindings and no browser;
   - **integration:** real local bindings (D1, R2, Queues through miniflare);
   - **DOM:** a real browser on fixture pages, with no app server: a Playwright config of its own, without `webServer`;
   - **E2E:** Playwright against the built app, on Chromium and WebKit;
   - **production smoke:** `just smoke` against `/api/health` and one real flow after every deploy.
2. **Each E2E suite tags its critical path `@critical`:** sign-in, the main flow, one write. That's about 10 tests, under 2 minutes, written as `test('…', { tag: '@critical' }, …)` and selected with `--grep @critical`. ("Smoke" already names the production check and `e2e/smoke.spec.ts`.)
3. **Accessibility on the critical pages:** `@axe-core/playwright` checks each page the `@critical` tests visit.
4. **A multi-tenant app has a cross-account leak test** before launch: account A can never read, change or list account B's rows, through any route. The test signs in as two accounts and walks every route that takes an id or lists rows.
5. **Web and mobile share one contract.** The `/api/v1` response schemas (zod) are tested once, and the Expo client's tests use the same schemas.

## What a test checks

1. **Behaviour, through the public surface:** the exported function or the HTTP route, never a private helper. One reason to fail per test. A test that checks five things is five tests.
2. **Expected values are literals from the spec.** Never compute the expected value with the code's own logic.
3. **The edges, not just the happy path:**
   - empty input;
   - the boundary values;
   - invalid values;
   - a rejected promise and the error path.
4. **No weak assertions.** `toBeDefined`, `toBeTruthy` or `length > 0` never stands alone. Before finishing, ask: _would this pass if the code were wrong?_
5. **Names state the behaviour.**
   - The subject goes in `describe`, the behaviour in `it`.
   - The `it` title is in the present tense, without "should", about 80 characters at most. That limit is reported, not enforced.
   - Existing tests are not renamed for length: a rename reads as a changed test.
6. **Many inputs, one check:** `test.each` or `test.for` (jest: `test.each`; pytest: `parametrize`).
7. **Snapshots are expected values, so they obey rule 2.**
   - An inline snapshot's body is written by hand before the code, never filled in by the first run.
   - Snapshots of existing output (characterisation) are allowed only to pin legacy behaviour before a change, and are marked as such.
   - Any changed snapshot, inline or `.snap`, counts as a changed test.
8. **Property tests where they pay:** parsers, serialisers, round trips, pure algorithms. Not CRUD, and never on D1.
   - fast-check: `retry: 0` on the test, print the seed and path on failure, and commit each counterexample as a literal case (`examples`).
   - Hypothesis: a CI profile with `deadline=None` and `derandomize=True`.
   - Property tests are exempt from rule 2; their examples are not.

## The real thing, not mocks

1. **Real, then fake, then mock.**
   - Your own database, queue and API run for real, locally.
   - Your own adapters get fakes.
   - Mocks only at the network edge, for services you don't own, through an injected `fetch` or msw. Mock your adapter, not the vendor's SDK.
   - In Python, patching an environment variable or a path is fine; patching your own collaborators is not.
2. **The clock and the random source.**
   - New modules take them as parameters.
   - Existing code may be tested with `vi.useFakeTimers({ toFake: ['Date'] })` and `vi.setSystemTime`, restored in `afterEach`. Fake only `Date`: faking every timer can hang awaits on miniflare.
   - No wall-clock thresholds in assertions. To show something stays cheap, count the work instead: SQLite's `set_trace_callback` counts statements, which stay flat as the data grows.
   - **Waiting is time too:** `sleep`, retry waits and server poll intervals are injected or shortened in tests. A fixture whose `shutdown()` waits out a poll interval, or a helper that really sleeps, can cost tens of seconds across a suite. Set `poll_interval=0.01` and pass a fake `sleep`.
3. **Each test owns its data, built by the template's builders** (`makeAccount()`, `makeOrder()`, a signed-in fixture), not by hand-written SQL.
4. **A shared seed is allowed only under stated invariants.** This is the fix for a slow file whose tests all read the same large dataset.
   - The file calls the database fixture once, in `beforeAll`, and seeds there. One seed is one file: a file that needs two seeds becomes two files. Set `hookTimeout: 30_000`, since seeding plus the first miniflare start outlasts vitest's 10 s default under load.
   - Tests that share it run through `readOnly(env)`, which throws on any statement that isn't `SELECT` or `WITH`.
   - A test that writes, or needs an empty or unusual database, stays in a "writes" file with its own fixture call per test.
5. **Nothing leaks between files** when a worker reuses modules (`isolate: false`):
   - `restoreMocks` and `unstubGlobals` are on;
   - fake timers are restored in `afterEach`;
   - a module-level cache has a reset the fixture calls.

## Order and honesty

1. **Test first, and show it failed for the right reason.**
   - **A bug fix** is checked mechanically: its test changes, applied alone to the commit before the fix, must fail on an assertion, not an import error.
   - **A new feature:** the agent's report includes the red run's output (test name and assertion message).
2. **Never edit, skip, loosen or delete an existing test to get green.** If a test looks wrong, an agent stops and hands back a DECISION NEEDED block.
3. **A changed test is always visible.** Adding tests is free. A commit that modifies or deletes lines in an existing test file, a snapshot or the test config must carry a `Test-change: <why>` trailer: a real git trailer, in the message's last paragraph, in the same block as any `Co-Authored-By:` line, with no blank line between them. Otherwise git doesn't read it as a trailer, and the mistake is easy to make. An added `.skip`, `.only`, `.todo`, `xit`, `skipIf` or `xfail` needs the trailer too: weakening by addition deletes no line.
   - The trigger is simply "existing test lines changed", which needs no parsing. It catches what a skip-pattern check misses: an edited expected value, a deleted assertion, a raised timeout, a narrowed `include`.
   - Skips are checked from the run itself: the runner's skipped tests must match an allowlist with a reason. An E2E suite may legitimately skip some tests per browser.
4. **The trailer is an audit trail, not a lock.** Subagents don't commit. Each subagent report ends with `Existing tests changed: file:line, why`, or `none`. The main session checks that against the diff before it writes the trailer, and `/review` reads every `Test-change:` commit.
5. **`.only` never runs anywhere:** `forbidOnly: true` and `allowOnly: false` always, not only in CI. To run one test, filter with `-t` or a file path.

## Strength

1. **Mutation testing, not coverage.** No coverage thresholds anywhere.
2. **`mutate-review` runs before a change is merged** when it touches the paths a repo lists as its core (`CORE_PATHS` in `.github/ci/config`: auth, scope, keys, payments). A script decides, not an agent's judgement. It mutates only the changed lines (`--mutate 'src/x.ts:12-40'`, from `git diff -U0`), with `--incremental`, and skips whole-suite (static) mutants unless `--full` is given. The repo's stage decides whether it runs at all ([`STAGES.md`](STAGES.md)): off at prototype, internal and hobby, blocking at pilot and production; run `--full` before a production release.
3. **Survivors are read, one by one.** `mutate-review` prints each one as `file:line mutator original → replacement`, with the tests that cover it, and lists uncovered code separately. Each survivor ends in one of two ways:
   - **A new test,** derived from the spec, not from current behaviour.
   - **`// Stryker disable next-line <mutator>: <reason>`** for an equivalent mutant. Only the main session approves a disable, never the agent that wrote the code.
4. **Fast fixtures first, but mutation runs isolated.** Mutation reruns the covering tests once per mutant, so fixture start-up dominates. Use one miniflare per worker for the normal run: it makes a suite markedly faster. But Stryker's per-test coverage loses mutants when modules are shared across files (`isolate: false`): it can report mutants as uncovered that an isolated run kills. So `mutate-review` runs with a vitest config of its own (`vitest.mutate.config.ts`, `isolate: true`) and treats an unexpected NoCoverage as a fault in the run, not a gap in the tests.
5. **A mutation run must not take the machine down.** Isolated, every test file loads `test/support.ts` afresh and starts its own miniflare; the scaffolds stop it after each file (`disposeShared`, called from `test/setup.ts` when `TEST_ISOLATED` is set, which `vitest.mutate.config.ts` does, with `maxWorkers: 2`). Without that, one run started hundreds of `workerd` and crashed a 16 GB Mac. `mutate-review` adds its own guards: one run per machine (a lock), concurrency from the machine's memory (`MUTATE_CONCURRENCY` overrides it), a refusal to start past 50 orphaned `workerd` or at critical memory pressure, a watchdog that stops a run whose own `workerd` pass the limit, and Stryker in its own process group, stopped with everything under it however the script ends.
6. **The main session runs it, once, in the background.** Never a subagent, never two at once, never under `timeout`, and never killed and started again: a run can take most of an hour. If it is too slow, narrow `BASE` or `CORE_PATHS`.

## Speed and reliability

1. **Budgets**, measured by a small reporter over the runner's JSON or junitxml output. `slowTestThreshold` only colours slow tests.
   - **Enforced on the Mac:**
     - a unit file under 1 s;
     - an integration file under 10 s;
     - the whole unit and integration run under 60 s;
     - the pre-push gate under 30 s.
   - **Printed in CI,** never failing there: the runner is slower.
   - Measure on a quiet machine, as the median of three runs, alternating before and after. Under load, the same code can take nearly twice as long.
   - The first file in each worker carries fixture start-up, so a file's time is read across runs.
   - A test whose job is breadth may exceed its file budget if it says so in a comment. A cross-account leak test that walks every route is the usual case; split it by route group before raising the budget.
2. **Flaky is broken.**
   - vitest `retry: 0`; Playwright `retries: 1`.
   - A test that passes only on retry makes CI open or update a GitHub issue labelled `flaky`.
   - `ci-check` reports any `flaky` issue older than a week.
   - Never raise retries to make a run green.
3. **`just test` runs every suite** the repo has, in its projects.
4. **Heavy runs take turns.** Several sessions or agents starting a suite, a browser run or a build at once can use up a Mac's memory. `heavy -- <command>` waits for a free slot (`HEAVY_SLOTS`, default 1) and for room in memory, says every 30 s what it waits for, then runs the command and passes on its exit code; `heavy status` shows who holds the slot. The scaffolds' `just test`, `just e2e`, `scripts/e2e-deploy.sh` and the pre-push hook call it when it is on the PATH and `CI` is unset; in CI, and inside a heavy run, a command runs at once. A wait counts against the pre-push budget, so a push that waits long leaves its checks to CI.

## Other stacks

| Stack  | The same rules, in its own terms                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| ------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Python | pytest with `parametrize`; unit and integration (a real temporary SQLite) by markers or folders, not projects; per-file budgets from `--junitxml` or a small plugin that counts setup and teardown as well as the call (`--durations` misses teardown, where a slow fixture shutdown hides); `time-machine` for the clock; `readOnly` is `PRAGMA query_only=ON`; factory functions instead of raw-SQL fixtures; `skipif`, `xfail` and `pytest.skip()` count as skips; retry 0 is pytest's default. mutmut needs a `pyproject.toml` (`also_copy` includes `tests/`; set `testpaths` and `norecursedirs` so pytest skips `mutants/`), selects mutants by function-name glob (`mutmut run "mypkg.parser.x_parse_date*"`), and marks an equivalent mutant `# pragma: no mutate`. That `pyproject.toml` becomes pytest's config, so a change to it is a test-config change. |
| Expo   | vitest, as the app-native scaffold sets it up, with the same rules as web; a project on jest (`jest-expo`) counts `xit`, `fit`, `xdescribe` and `test.todo` under the guard; `test.each` in both                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| Swift  | XCTest or Swift Testing: `XCTSkip` and `.disabled` count as skips; a skip made in the scheme is checked in the scheme file                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |

## Agents

1. **Before writing or changing a test, load the `testing` skill.** The agent briefs say so by name.
2. **The `implementer` agent carries this block, word for word.** A test in `tests/` checks that its brief contains it exactly.

   <!-- agent-summary:start -->

   Tests: load the `testing` skill before writing or changing one. Write the test first and record its failing run. Never edit, skip, loosen or delete an existing test to get green: hand back DECISION NEEDED. No weak assertions: would it pass if the code were wrong? Mock only at the network edge. End your report with `Existing tests changed: file:line, why` or `none`. Long commands (a full suite, E2E, a build, mutation testing) run in the background (a suite, E2E run or build through `heavy --` when `heavy` is on the PATH, so parallel agents take turns) and you wait for them to exit: never under `timeout`, never killed and started again; if one looks stuck, hand back DECISION NEEDED with what is running. Never run `mutate-review`: the main session runs it, once.
   <!-- agent-summary:end -->

3. **The `mechanic` agent gets a stricter line:** never touch a test file the brief doesn't name, and report any failing check.
4. **Learning from weak tests.** When a production bug or a mutation survivor shows a test was weak, the project records the pattern in its `CLAUDE.md`, so its next test avoids it.
5. **Existing tests are brought in line as their files are touched,** not in one sweep.

## Where tests run

| When                                                  | What runs                                                                                                                                                                     | Where                  |
| ----------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------- |
| Before every push                                     | lint; typecheck; the unit project; integration tests related to the changed files (above a set number, those are left to CI); Markdown; content schema; the test-change check | the Mac, pre-push gate |
| A push or PR with code                                | one job: the test-change check, lint, typecheck, unit, integration, DOM, build, then E2E `@critical` (Chromium on PRs, both browsers on `main`)                               | GitHub                 |
| A push with only content, notes or docs               | nothing                                                                                                                                                                       | —                      |
| Before merging a change to a repo's listed core paths | `mutate-review` on the changed lines                                                                                                                                          | the Mac                |
| `just deploy`                                         | the full E2E suite in deploy mode, then the deploy, then `just smoke` against production                                                                                      | the Mac                |
| By hand                                               | `just e2e-full`, `mutate-review`, or a CI run started by hand                                                                                                                 | either                 |

No scheduled or nightly runs.

## Elsewhere

1. **Facts in docs are tested.** Commands, routes and variable names in `docs/` are checked by a test or included from real files (the documentation standard in [`DEV-GUIDELINES.md`](DEV-GUIDELINES.md)).
2. **Every tool has `tests/<tool>.sh`** with its own CI step (the CLI contract in [`DEV-GUIDELINES.md`](DEV-GUIDELINES.md)).
