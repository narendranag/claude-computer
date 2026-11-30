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

`just setup` · `just run` (http://localhost:3000) · `just test` · `just e2e` · `just lint` · `just migrate` · `just preview` · `just deploy`

## Health

`GET /api/health` (answered in `src/server.ts` before the app) answers `{ ok, version, missing, db }`: `missing` names each required binding or secret that is not there (names, never values), and the status is 503 while anything is missing or the database does not answer. The list is `REQUIRED_BINDINGS` and `REQUIRED_SECRETS` in `src/health.ts`: add a name there when the app starts to need one, with a test.

## Deploy

`just deploy` refuses unless the `ci` workflow is green on this exact commit and the tree is clean (`.github/ci/ci-green.sh`); push, wait for CI, run it again. Then it builds, applies the migrations to the remote D1, runs `wrangler deploy --var GIT_SHA:<commit>` and checks `/api/health` (`just smoke`). A migration runs before the new code, so make each one safe for the code that is live now: add first, drop in a later deploy.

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
