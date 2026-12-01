import { defineConfig, mergeConfig } from "vitest/config";
import base from "./vitest.config";

// scripts/mutate-review.sh runs the tests with this config, not vitest.config.ts: Stryker's per-test coverage loses
// mutants when vitest shares modules across files (isolate: false), so it reports code that tests do cover as uncovered.
// Isolated, each file loads its own modules; a run is slower, and the mutants are found (docs/TESTING.md, "Strength" 4).
// At most two workers and TEST_ISOLATED, as in the web and ssr templates: there each worker and each file starts a
// miniflare, and TEST_ISOLATED makes test/setup.ts stop it. Add a database and this config is already right.
export default mergeConfig(
  base,
  defineConfig({ test: { isolate: true, maxWorkers: 2, env: { TEST_ISOLATED: "1" } } }),
);
