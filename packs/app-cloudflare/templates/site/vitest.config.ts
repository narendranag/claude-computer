import { defineConfig } from "vitest/config";

// A site has no bindings, so there is one kind of test here: unit (pure logic, no D1), in a project of its own so
// `vitest run --project unit` and the time budget treat it as the web and ssr templates do. Their integration project,
// the shared miniflare and `readOnly` come with a database: start from `new-app web` if the site needs one.
// `.only` never runs (allowOnly: false) and a test never retries (retry: 0), here or in CI; mocks and stubbed
// globals are put back after every test, so nothing leaks between files.
export default defineConfig({
  test: {
    hookTimeout: 30_000,
    maxWorkers: 4,
    allowOnly: false,
    retry: 0,
    restoreMocks: true,
    unstubGlobals: true,
    projects: [{ extends: true, test: { name: "unit", include: ["test/*.test.ts"] } }],
  },
});
