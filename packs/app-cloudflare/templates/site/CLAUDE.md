# __NAME__

<!-- /new-app replaces this stub. Keep it short: what, for whom, how to run it. -->

**What:** _one sentence_
**For:** _me / family / public_
**Target:** site (app-cloudflare pack)

## Context

- Your instance (`$CC_HOME`) holds your machines, secrets and decisions. How every project is built: `docs/DEV-GUIDELINES.md` in the claude-computer product. Deviations are listed below with the reason.
- Tasks: `TASKS.md` in this folder. Decisions: `DECISIONS.md`.

## Stack

Astro (`src/pages/`), built to static files and served by one Cloudflare Worker (`@astrojs/cloudflare`); no database. A route that must run code sets `export const prerender = false` (`src/pages/health.ts`); bindings are read with `import { env } from "cloudflare:workers"`. Biome, vitest, Playwright, pnpm. Need a database or an API? Start from `new-app web` instead.

Deviations from DEV-GUIDELINES: _none_

## Run

`just setup` · `just run` (http://localhost:4321) · `just test` · `just e2e` · `just e2e-full` · `just mutate-review` · `just lint` · `just preview` · `just deploy`

## Tests

Load the `testing` skill before you write or change a test; the rules are in `docs/TESTING.md` of the claude-computer product. In short:

- `test/*.test.ts` is the **unit** project (pure logic, no bindings). A site has no database, so there is no integration project; if the site needs one, start from `new-app web`, whose `test/support.ts` has the real local D1 and the `readOnly` guard. Expected values are literals, never computed with the code's own logic, and a clock is a parameter (`src/lib/copyright.ts` and its test show both).
- `e2e/critical.spec.ts` holds the `@critical` tests, each page checked with axe. CI runs `--grep @critical` (Chromium on a pull request, Chromium and WebKit on `main`).
- `just test` runs the unit project, then checks each file's time against its budget (1 s a unit file, 60 s a run; `.github/ci/config`). A file that is slow on purpose says `// budget: breadth — <why>` in its first lines.
- A commit that changes an existing test, a snapshot or a test config carries a `Test-change: <why>` trailer; the pre-push hook and CI check it. Never skip a test or add `.only`; never raise retries.
- Before merging a change to a core path (`CORE_PATHS` in `.github/ci/config`: sign-in, scoping, keys, payments), run `just mutate-review`: it mutates only the changed lines and prints each survivor as `file:line mutator original → replacement` with the tests that cover it. Read each one: a new test derived from the spec, or `// Stryker disable next-line <mutator>: <reason>` that the main session approves. A NoCoverage it reports as a fault in the run is not a missing test. A test that passes only on retry makes CI open a `flaky` issue: fix the test, never raise retries.

## Health

`GET /health` answers `{ ok, version, missing }` (and `"e2e": "skipped"` after a `--skip-e2e` deploy): `missing` names each required binding or secret that is not there (names, never values), and the status is 503 while anything is missing. The list is `REQUIRED_BINDINGS` and `REQUIRED_SECRETS` in `src/lib/health.ts`: add a name there when the site starts to need one, with a test.

## Deploy

`just deploy` refuses unless the `ci` workflow is green on this exact commit and the tree is clean (`.github/ci/ci-green.sh`); push, wait for CI, run it again. Then it runs the full E2E suite in deploy mode (`scripts/e2e-deploy.sh`: Chromium and WebKit on a fresh server, one suite at a time on the machine; a commit that passed is stamped and not run again; `just e2e-full` runs it ahead of time), builds, runs `wrangler deploy --var GIT_SHA:<commit>` and checks `/health` (`just smoke`). `just deploy --skip-e2e` is the owner's alone: a Claude session never passes it (the script refuses), and the health route then says `"e2e": "skipped"`.

Before the first deploy (yours to do, not an agent's): `pnpm exec wrangler login`, or a `CLOUDFLARE_API_TOKEN` from your secrets store (`secrets exec --only CLOUDFLARE_API_TOKEN,CLOUDFLARE_ACCOUNT_ID -- just deploy`). Set `site` in `astro.config.mjs` to the real address. For a custom domain, add it to the Worker in the Cloudflare dashboard, then `https-check <domain>`.

Secrets come from your instance's sops store and are never committed: `pnpm exec wrangler secret put NAME` takes the value on stdin. Local values go in `.dev.vars` (git-ignored, never deployed).

## Errors

Set the secret `SENTRY_DSN` to any Sentry-compatible tracker's DSN (`pnpm exec wrangler secret put SENTRY_DSN`) and `src/lib/report.ts` sends the Worker routes' unhandled errors there; unset, nothing is sent. It sends only the error, its stack and the release (the commit), and is wired into `/health`; call `report(err, env)` in any route you add. The pages are static files and never fail on the server.

## Analytics

Marketing analytics: GA4 through Google Tag Manager, defined in `analytics.yaml` and applied with `analytics setup` / `analytics sync` (the google pack) (`docs/DEV-GUIDELINES.md`, "Analytics"). Set the real `domain` before the first `analytics setup`. Marketing events only (sign-up, lead, purchase). Never `analytics publish` without asking.
