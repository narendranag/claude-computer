# E2E, DOM and production smoke

## `@critical`

- Tag the critical path: sign-in, the main flow, one write. That is about 10 tests, under 2 minutes:
  `test('signs in with an email code', { tag: '@critical' }, async ({ page }) => { … })`.
- Select them with `--grep @critical`. CI runs that on every pull request (Chromium) and runs both browsers on the main branch. The full suite runs once, just before a deploy.
- "Smoke" means the production check after a deploy (`just smoke`, `e2e/smoke.spec.ts` in the app templates). Don't use it as a tag.

## Before a deploy

When the full suite runs ahead of a deploy:

- start a fresh server on its own port, never one already running (`reuseExistingServer: false`);
- `forbidOnly: true`;
- set the number of workers to what the machine can carry;
- run one suite at a time on a machine;
- after the deploy, run the production smoke against the live site.

## Data and isolation

- Every test signs in as a fresh account from the fixture. No two tests share a user or rows, so any test runs in parallel and in any shard.
- A multi-tenant app has a cross-account leak test before launch: account A can never read, change or list account B's rows, through any route.

## Accessibility

`@axe-core/playwright` checks each page the `@critical` tests visit. A new violation fails the test.

## DOM tests

A test that drives a real browser on fixture pages, with no app server, uses a Playwright config of its own, without `webServer`. In the main config it would wait for a build, a migration and a preview server first.

## Failures

- Keep traces, screenshots and video only on failure.
- CI uploads `playwright-report/` and `test-results/` with `if: failure()`.
- Read the trace before guessing.
