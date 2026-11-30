import { defineConfig } from "vitest/config";

// Two projects (docs/TESTING.md, "Layers" 1), so each has its own budget and can be run and timed alone:
//   unit         test/*.test.ts: pure logic, no bindings (`vitest run --project unit`);
//   integration  test/integration/*.test.ts: a real local D1 (localEnv) through wrangler's platform proxy, without
//                the Cloudflare plugin (`vitest run --project integration`).
// A file that calls localEnv goes in test/integration/. The split is by folder because scripts/test-budget.mjs
// classifies by path (CI_INTEGRATION_GLOB in .github/ci/config), and vitest's junit report doesn't name the project.

// isolate: false keeps a worker's modules between files, so test/support.ts starts one miniflare per worker and
// not one per test; each localEnv() call empties the database again. Because modules outlive a file, nothing may
// leak from one to the next: restoreMocks and unstubGlobals are on, and test/setup.ts puts real timers back.
// `.only` never runs (allowOnly: false) and a test never retries (retry: 0), here or in CI.
// A change to a migration or to the Worker's bindings reruns every test `vitest related` would otherwise skip.
export default defineConfig({
  test: {
    testTimeout: 30_000,
    // Seeding in beforeAll plus the first miniflare start outlasts the 10 s default under load.
    hookTimeout: 30_000,
    // At most four workers; each one starts a miniflare.
    maxWorkers: 4,
    isolate: false,
    allowOnly: false,
    retry: 0,
    restoreMocks: true,
    unstubGlobals: true,
    setupFiles: ["test/setup.ts"],
    forceRerunTriggers: [
      "**/package.json/**",
      "**/vitest.config.*/**",
      "drizzle/**/*.sql",
      "wrangler.jsonc",
    ],
    projects: [
      { extends: true, test: { name: "unit", include: ["test/*.test.ts"] } },
      { extends: true, test: { name: "integration", include: ["test/integration/**/*.test.ts"] } },
    ],
  },
});
