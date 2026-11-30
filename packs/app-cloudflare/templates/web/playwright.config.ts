import { defineConfig, devices } from "@playwright/test";

// End to end in Playwright's bundled Chromium and WebKit (never Google Chrome), against the production
// build running in workerd (`vite preview`) with a local, migrated D1.
//
// Three ways to run it (docs/CI.md):
//   CI           the `@critical` tests (`--grep @critical`) on the build the job already made (E2E_PREBUILT=1)
//   just e2e     everything, on your own server, reused if one is already up on port 4173
//   E2E_DEPLOY=1 the deploy gate (scripts/e2e-deploy.sh): a fresh server on its own port, never a running one
const deploy = process.env.E2E_DEPLOY === "1";
const port = deploy ? Number(process.env.E2E_PORT ?? 4319) : 4173;
const build = process.env.E2E_PREBUILT === "1" ? "" : "pnpm build && ";

export default defineConfig({
  testDir: "./e2e",
  fullyParallel: true,
  // `.only` never runs, anywhere: to run one test, filter with -g or a file path.
  forbidOnly: true,
  // A test that passes only on retry is a flaky test to fix, not a pass.
  retries: 1,
  // At most 4 at once; the CI runner has 2 vCPUs. scripts/e2e-deploy.sh passes E2E_WORKERS to --workers.
  workers: Number(process.env.E2E_WORKERS ?? (process.env.CI ? 2 : 4)),
  // In CI the JSON report is what scripts/flaky-report.sh reads: a test that passed only on retry has status "flaky".
  reporter: process.env.CI
    ? [
        ["list"],
        ["github"],
        ["html", { open: "never" }],
        ["json", { outputFile: "playwright-report/results.json" }],
      ]
    : "list",
  use: {
    baseURL: `http://localhost:${port}`,
    trace: "retain-on-failure",
    screenshot: "only-on-failure",
    video: "retain-on-failure",
  },
  projects: [
    { name: "chromium", use: { ...devices["Desktop Chrome"] } },
    { name: "webkit", use: { ...devices["Desktop Safari"] } },
  ],
  webServer: {
    command: `${build}pnpm db:migrate:local && pnpm exec vite preview --port ${port} --strictPort`,
    url: `http://localhost:${port}/api/health`,
    reuseExistingServer: !process.env.CI && !deploy,
    timeout: 180_000,
  },
});
