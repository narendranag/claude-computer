// .mts: the project is CommonJS, and this file is ESM.
import { defineConfig } from "vitest/config";

// The test settings of docs/TESTING.md: a test that passes only on a retry is broken, so there are no retries; a
// stray `.only` never runs; mocks and stubbed globals are put back after every test, so nothing leaks between them.
export default defineConfig({
  test: {
    retry: 0,
    allowOnly: false,
    restoreMocks: true,
    unstubGlobals: true,
  },
});
