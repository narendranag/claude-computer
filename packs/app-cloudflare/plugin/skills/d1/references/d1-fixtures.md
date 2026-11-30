# D1 fixtures: one database per worker

The pattern behind the `web` and `ssr` scaffolds' `test/support.ts` and `test/builders.ts`. The rules it serves are in `docs/TESTING.md` ("The real thing, not mocks"); load the `testing` skill before writing a test.

A test that calls `localEnv()` lives in `test/integration/`: that folder is the `integration` vitest project and what the budget script counts as integration (`CI_INTEGRATION_GLOB` in `.github/ci/config`). Everything else directly in `test/` is `unit`. The `site` scaffold has no database, so it has only the unit project.

## One miniflare per worker

- `vitest.config.ts` sets `isolate: false`, so a worker keeps its modules between files.
- `localEnv({ migrate: true })` starts `getPlatformProxy({ persist: false })` once per worker, runs every `drizzle/*.sql` migration, and empties every table on each call. Starting miniflare is most of a test's time, so starting one per test makes a suite many times slower. Bind an R2 bucket and the fixture should empty it too (list, then delete, page by page).
- `localEnv({ migrate: false })` gives a throwaway database with no migrations, for the states before a migration has run. It has to be disposed.

## Each test owns its data

- Build rows with the builders in `test/builders.ts` (`makeNote()` in the scaffold; `makeAccount()`, `makeOrder()` and a signed-in fixture in an app that has them), not hand-written `INSERT`s.
- Each builder takes overrides for just the fields the test is about, fills the rest with something valid, inserts through the same Drizzle schema the app uses, and returns the row.
- Expected values are literals. Never read the expected value back out of the database with the code under test.

## A shared seed, when the seed is expensive

Use it only when one file's tests all read the same large dataset.

```ts
let env: Env;
beforeAll(async () => {
  const e = await localEnv({ migrate: true });
  await seedCatalogue(e.env);
  env = readOnly(e.env);
});
```

- **One `localEnv` call per file,** in `beforeAll`. Another call would empty the shared database.
- **One seed is one file.** A file that needs two seeds becomes two files. Set `hookTimeout: 30_000`: seeding plus the first miniflare start outlasts vitest's 10 s default under load.
- **`readOnly(env)`** wraps `DB.prepare`, `DB.exec`, `DB.batch` and the session `DB.withSession` hands out, and throws on any statement that isn't `SELECT` or `WITH` (a comment or whitespace in front doesn't hide one). A test that writes, or needs an empty or unusual database, goes in a "writes" file with its own fixture call per test. `test/integration/read-only.test.ts` in the scaffold is both: a shared-seed file, and the test of `readOnly` itself; `notes.test.ts` is a writes file.

## Nothing leaks between files

With `isolate: false`, module state survives into the next file in the same worker:

- `restoreMocks: true` and `unstubGlobals: true` in the vitest config;
- fake timers restored in `afterEach` (`test/setup.ts` puts real timers back after every test);
- every module-level cache has a reset that the fixture calls.

## Speed

- `just test` runs both projects and then `scripts/test-budget.mjs`: a unit file under 1 s, an integration file under 10 s, the run under 60 s. A file that is slow on purpose says `// budget: breadth — <why>` in its first lines. Split a slow seed file before raising a budget.
- The pre-push gate runs the unit project in full and `just related`: the integration tests that import a changed file, or all of them when a migration or `wrangler.jsonc` changed, left to CI above `RELATED_MAX` changed files (default 12).
