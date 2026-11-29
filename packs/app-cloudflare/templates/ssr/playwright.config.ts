import { defineConfig, devices } from "@playwright/test";

// End-to-end tests run in Playwright's bundled Chromium (never Google Chrome), against the dev
// server, which runs the Worker in workerd with a local D1.
export default defineConfig({
  testDir: "./e2e",
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  retries: process.env.CI ? 2 : 0,
  reporter: process.env.CI ? "github" : "list",
  use: { baseURL: "http://localhost:3000", trace: "on-first-retry" },
  projects: [{ name: "chromium", use: { ...devices["Desktop Chrome"] } }],
  webServer: {
    command: "pnpm dev --port 3000 --strictPort",
    url: "http://localhost:3000/api/health",
    reuseExistingServer: !process.env.CI,
  },
});
