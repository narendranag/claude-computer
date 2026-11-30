# __NAME__

<!-- /new-app replaces this stub. Keep it short: what, for whom, how to run it. -->

**What:** _one sentence_
**For:** _me / family / public_
**Target:** ssr (app-cloudflare pack)

## Context

- Your instance (`$CC_HOME`) holds your machines, secrets and decisions. How every project is built: `docs/DEV-GUIDELINES.md` in the claude-computer product. Deviations are listed below with the reason.
- Tasks: `TASKS.md` in this folder. Decisions: `DECISIONS.md`.

## Stack

TanStack Start (React, file routes in `src/routes/`) on Vite, rendered on the server in one Cloudflare Worker whose entry is `src/server.ts`. D1 through Drizzle (`src/db/schema.ts`, SQL in `drizzle/`; in a server function, `import { env } from "cloudflare:workers"` gives the bindings). Biome, vitest, Playwright, pnpm. `src/routeTree.gen.ts` is written by `vite dev` and `vite build`; commit it.

Deviations from DEV-GUIDELINES: _none_

## Run

`just setup` · `just run` (http://localhost:3000) · `just test` · `just e2e` · `just e2e-full` · `just mutate-review` · `just lint` · `just migrate` · `just preview` · `just deploy`

## Tests

Load the `testing` skill before you write or change a test; the rules are in `docs/TESTING.md` of the claude-computer product. In short:

- `test/*.test.ts` is the **unit** project (pure logic, no bindings); `test/integration/` is the **integration** project, on a real local D1 (`localEnv()` in `test/support.ts`, one miniflare per worker). Builders in `test/builders.ts` make each test's rows. A file that seeds once in `beforeAll` reads through `readOnly(env)`; a test that writes goes in a file of its own (`test/integration/notes.test.ts` is one, `read-only.test.ts` the other). Expected values are literals, never computed with the code's own logic.
- `e2e/critical.spec.ts` holds the `@critical` tests, each page checked with axe. CI runs `--grep @critical` (Chromium on a pull request, Chromium and WebKit on `main`).
- `just test` runs every project, then checks each file's time against its budget (1 s a unit file, 10 s an integration file, 60 s a run; `.github/ci/config`). A file that is slow on purpose says `// budget: breadth — <why>` in its first lines.
- A commit that changes an existing test, a snapshot or a test config carries a `Test-change: <why>` trailer; the pre-push hook and CI check it. Never skip a test or add `.only`; never raise retries.
- Before merging a change to a core path (`CORE_PATHS` in `.github/ci/config`: sign-in, scoping, keys, payments), run `just mutate-review`: it mutates only the changed lines and prints each survivor as `file:line mutator original → replacement` with the tests that cover it. Read each one: a new test derived from the spec, or `// Stryker disable next-line <mutator>: <reason>` that the main session approves. A NoCoverage it reports as a fault in the run is not a missing test. A test that passes only on retry makes CI open a `flaky` issue: fix the test, never raise retries.

## Health

`GET /api/health` (answered in `src/server.ts` before the app) answers `{ ok, version, missing, db }` (and `"e2e": "skipped"` after a `--skip-e2e` deploy): `missing` names each required binding or secret that is not there (names, never values), and the status is 503 while anything is missing or the database does not answer. The list is `REQUIRED_BINDINGS` and `REQUIRED_SECRETS` in `src/health.ts`: add a name there when the app starts to need one, with a test.

## Deploy

`just deploy` refuses unless the `ci` workflow is green on this exact commit and the tree is clean (`.github/ci/ci-green.sh`); push, wait for CI, run it again. Then it runs the full E2E suite in deploy mode (`scripts/e2e-deploy.sh`: Chromium and WebKit on a fresh server, one suite at a time on the machine; a commit that passed is stamped and not run again; `just e2e-full` runs it ahead of time), builds, applies the migrations to the remote D1, runs `wrangler deploy --var GIT_SHA:<commit>` and checks `/api/health` (`just smoke`). `just deploy --skip-e2e` is the owner's alone: a Claude session never passes it (the script refuses), and the health route then says `"e2e": "skipped"`. A migration runs before the new code, so make each one safe for the code that is live now: add first, drop in a later deploy.

Before the first deploy, in order (yours to do, not an agent's):

1. `pnpm exec wrangler login`, or a `CLOUDFLARE_API_TOKEN` from your secrets store (`secrets exec --only CLOUDFLARE_API_TOKEN,CLOUDFLARE_ACCOUNT_ID -- just deploy`).
2. `pnpm exec wrangler d1 create __NAME__ --location <region near your users>`, then paste the `database_id` into `wrangler.jsonc`. `just deploy` refuses while it is the placeholder.
3. Add the repo's secrets `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID` only if CI will deploy; this scaffold deploys from your machine.

Secrets come from your instance's sops store and are never committed: `pnpm exec wrangler secret put NAME` takes the value on stdin. Local values go in `.dev.vars` (git-ignored, never deployed).

## Errors

Set the secret `SENTRY_DSN` to any Sentry-compatible tracker's DSN (`pnpm exec wrangler secret put SENTRY_DSN`) and the Worker reports its unhandled errors; unset, nothing is sent and nothing is collected beyond the error, its stack and the release (the commit). `src/server.ts` wraps the entry with `Sentry.withSentry`. To report from the browser too, add `@sentry/react` and a public DSN in a `VITE_` variable.

## Email

Off until you configure it. `src/mail.ts` (`mailConfigured`, `sendMail`) sends text, and optional HTML, through Cloudflare Email Service's `send_email` binding: no key. To turn it on: onboard a sending subdomain (such as `send.<your domain>`) for Email Sending in the Cloudflare dashboard (its DNS setup adds the SPF and DKIM records; add a DMARC record yourself), uncomment the `send_email` binding and `MAIL_FROM` in `wrangler.jsonc`, and deploy. Then `await sendMail(env, { to, subject, text, html })` returns `{ messageId }`; the binding's errors carry a `code` (`E_RECIPIENT_SUPPRESSED`, `E_RATE_LIMIT_EXCEEDED`, `E_DAILY_LIMIT_EXCEEDED`, ...). On the free plan it sends only to verified destination addresses of your account. Send a plain-text part with every HTML message, put identifiers and links in the body rather than untrusted text, and rate-limit whatever calls it. To make `/api/health` require it, add `"EMAIL"` to `REQUIRED_BINDINGS` and `"MAIL_FROM"` to `REQUIRED_SECRETS` (it reads vars too) in `src/health.ts`. Bounces and complaints go to Cloudflare's suppression list; to react to delivery events, send them to a Queue (an event subscription on the sending domain).

## Analytics

Marketing analytics: GA4 through Google Tag Manager, defined in `analytics.yaml` and applied with `analytics setup` / `analytics sync` (the google pack) (`docs/DEV-GUIDELINES.md`, "Analytics"). Set the real `domain` before the first `analytics setup`. Marketing events only (sign-up, lead, purchase). Never `analytics publish` without asking.
