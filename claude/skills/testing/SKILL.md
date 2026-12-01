---
name: testing
description: How projects made with claude-computer write and change tests — unit, integration on real local bindings, DOM, Playwright E2E with @critical, production smoke; literal expected values, edges, no weak assertions, mocks only at the network edge, an injected clock, test first, never weakening a test (the Test-change trailer), mutation review instead of coverage, budgets and flaky tests. Use before writing, fixing, renaming, skipping or deleting any test, when a test fails or is flaky, when asked to add tests or coverage, or to review whether tests are good enough, in any repo, even if the word test isn't used (e.g. "make sure this works", "cover this bug").
built_from: docs/TESTING.md
built_from_sha256: 3b6719b893ec3351bd4a0699607913a7f51356ca33ce8860a18769a0cfd9adb2
---

# Testing

Built from `docs/TESTING.md` in the product. If the two disagree, the document wins and this skill is rebuilt; `tests/skills.sh` in the product fails when the document changes and the skill does not. The reasons are in the document. This page is how to apply it.

**Some of the tooling below comes with the app templates** (`mutate-review`, a `readOnly` helper and builders for test data, a budget reporter, a test-change check in the pre-push gate and CI). Where the project has it, use it. Where it does not, do the same by hand, as each section says: read your own diff for changed tests, run the mutation tool directly, time files from the runner's output. The rules do not depend on the tool.

## Before you write a test

- **Know which kind it is,** and put it in that project:
  - **unit:** pure logic, no bindings and no browser;
  - **integration:** real local bindings (a database, object storage, a queue);
  - **DOM:** a real browser on fixture pages, no app server;
  - **E2E:** Playwright against the built app;
  - **production smoke:** one check of `/api/health` and one real flow after every deploy (`just smoke` in the app templates).
- **Write it first** and run it red. A bug fix's test must fail on an assertion against the code before the fix, not on an import error. Keep the red run's output (test name and assertion message) for your report.

## What every test does

1. **Checks behaviour through the public surface** (the exported function, the HTTP route), never a private helper, with one reason to fail. A test that checks five things is five tests.
2. **Expects literal values from the spec.** Never compute the expected value with the code's own logic.
3. **Covers the edges:** empty input, the boundary values, invalid values, a rejected promise, the error path.
4. **Asserts something a wrong implementation would fail.** `toBeDefined`, `toBeTruthy` or `length > 0` never stand alone. Before finishing, ask: would this pass if the code were wrong?
5. **Is named for the behaviour:** the subject in `describe`, the behaviour in `it`, present tense, no "should", about 80 characters.
6. **Uses `test.each` or `test.for`** (pytest: `parametrize`) for one check over many inputs.
7. **Treats snapshots as expected values:** write an inline snapshot's body by hand before the code. Never let the first run fill it, and never update snapshots blindly. A snapshot of existing output is allowed only to pin legacy behaviour before a change, and is marked as such.
8. **Runs against the real thing.** Real, then fake, then mock: the project's own database, queue and API run for real, locally; its own adapters get fakes; a mock belongs only at the network edge, for a service the project doesn't own, through an injected `fetch` or msw. Mock your adapter, not the vendor's SDK.
9. **Controls time, waiting and randomness.** New code takes the clock and the random source as parameters. In existing code, fake only `Date` (`vi.useFakeTimers({ toFake: ['Date'] })` and `vi.setSystemTime`), restored in `afterEach`: faking every timer can hang awaits on miniflare. Inject `sleep` and shorten poll intervals, since real waits are where slow suites hide. Show that something stays cheap by counting the work (statements, calls), never by timing it.
10. **Owns its data.** Each test builds what it needs with the project's builders or factories (an account, an order, a signed-in fixture), not hand-written SQL. A seed shared by a whole file is allowed only under stated rules; see the D1 note below.
11. **Leaves nothing behind for the next file** when a worker reuses modules (`isolate: false`): `restoreMocks` and `unstubGlobals` on, fake timers restored in `afterEach`, a module-level cache with a reset the fixture calls.

**Property tests** where they pay (parsers, serialisers, round trips, pure algorithms), never on CRUD or a database: [references/property.md](references/property.md).

**A multi-tenant app** has a cross-account leak test before launch: sign in as two accounts and walk every route that takes an id or lists rows; account A must never read, change or list account B's rows. **Web and mobile share one contract:** the response schemas of the versioned API are tested once, and the mobile client's tests use the same schemas.

**D1 fixtures** (a per-worker local D1, `readOnly` and the shared-seed rules) are in the `d1` skill when the app-cloudflare pack is on. Without it, the rule still holds: one seed per file, made once, and tests that share it only read.

## Never

- **Never edit, skip, loosen or delete an existing test to get green.** If a test looks wrong, stop and hand back a DECISION NEEDED block, with the test, what it expects and why you think it is wrong.
- **Never leave `.only`.** Use `forbidOnly: true` (Playwright) and `allowOnly: false` (vitest) always, not only in CI. To run one test, filter with `-t` or a file path.
- **Never raise retries or timeouts** to make a run pass.

## A changed test is visible

- Adding tests is free.
- A commit that modifies or deletes lines in an existing test file, a snapshot or the test config, or adds a skip, `.only`, `.todo`, `xit`, `skipIf` or `xfail`, carries a `Test-change: <why>` git trailer. It goes in the message's last paragraph, in the same block as any `Co-Authored-By:` line, with no blank line between them, or git does not read it as a trailer. If the project has a test-change check in its pre-push gate and CI, it enforces this; if not, check your own diff before you commit.
- A subagent does not commit. It ends its report with `Existing tests changed: file:line, why`, or `none`, and the main session checks that against the diff before writing the trailer.
- Do not rename existing tests for length: a rename reads as a changed test. Bring old tests in line as their files are touched, not in one sweep.

## Strength, speed, flakiness

- **Mutation testing, not coverage.** No coverage thresholds. Coverage says a line ran; mutation says whether a test would notice it change. For a change to a project's core paths (auth, scope, keys, payments), run `mutate-review` on the changed lines if the project has it, otherwise run the mutation tool by hand on them, and deal with every survivor: [references/mutation.md](references/mutation.md). It runs at the pilot and production stages (`docs/STAGES.md`); the main session runs it, once, in the background.
- **Budgets:** a unit file under 1 s, an integration file under 10 s, the unit and integration run under 60 s, the pre-push gate under 30 s, measured on a quiet machine (the median of three runs). The slower CI runner prints them and does not fail on them. If the project has a budget reporter, `just test` runs it; if not, read the runner's JSON or junitxml timings. A slow file gets fixed (seed once, split it, inject the waits), not tolerated. A test whose job is breadth may exceed its file budget if a comment says so.
- **Flaky is broken:** vitest `retry: 0`, Playwright `retries: 1`. A test that passes only on retry is reported as an issue labelled `flaky`, and fixed. Never raise retries.
- **`just test` runs every suite** the project has, in its projects.
- **Long commands go in the background.** Anything that may outlast the shell tool's limit (a full suite, E2E, a build, mutation testing) runs in the background, and you wait for its exit notice. Never wrap it in `timeout`. A suite, E2E run or build goes through `heavy --` when `heavy` is on the PATH, so parallel sessions take turns instead of running at once.
- **Never kill and rerun.** If something looks stuck, stop and hand back the decision with what is running (`pgrep -lx workerd`, `pgrep -lf vitest`). A killed run leaves its children behind, and a second one doubles them.
- **When a weak test is found** (a production bug or a mutation survivor shows it), add the pattern to the project's `CLAUDE.md` so the next test avoids it.

## References (load when needed)

- [references/e2e.md](references/e2e.md): `@critical`, deploy mode, accessibility, the DOM config.
- [references/mutation.md](references/mutation.md): mutation review, reading survivors, Stryker and mutmut setup.
- [references/property.md](references/property.md): fast-check and Hypothesis, seeds, counterexamples.
- [references/other-stacks.md](references/other-stacks.md): Python, Expo and Swift equivalents.
