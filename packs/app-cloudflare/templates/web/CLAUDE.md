# __NAME__

<!-- /new-app replaces this stub. Keep it short: what, for whom, how to run it. -->

**What:** _one sentence_
**For:** _me / family / public_
**Target:** web (app-cloudflare pack)

## Context

- Your instance (`$CC_HOME`) holds your machines, secrets and decisions. How every project is built: `docs/DEV-GUIDELINES.md` in the claude-computer product. Deviations are listed below with the reason.
- Tasks: `TASKS.md` in this folder. Decisions: `DECISIONS.md`.

## Stack

Vite + React + TanStack Router in `src/client/`; a Hono API in `src/worker/` (`/api/*`); both ship as one Cloudflare Worker, with the built app as its static assets. D1 through Drizzle (`src/worker/db/schema.ts`, SQL in `drizzle/`). Biome, vitest, Playwright, pnpm.

Deviations from DEV-GUIDELINES: _none_

## Run

`just setup` · `just run` (http://localhost:5173) · `just test` · `just e2e` · `just lint` · `just migrate` · `just preview` · `just deploy`

## Health

`GET /api/health` answers `{ ok, version, missing, db }`: `missing` names each required binding or secret that is not there (names, never values), and the status is 503 while anything is missing or the database does not answer. The list is `REQUIRED_BINDINGS` and `REQUIRED_SECRETS` in `src/worker/health.ts`: add a name there when the app starts to need one, with a test.

## Deploy

`just deploy` refuses unless the `ci` workflow is green on this exact commit and the tree is clean (`.github/ci/ci-green.sh`); push, wait for CI, run it again. Then it builds, applies the migrations to the remote D1, runs `wrangler deploy --var GIT_SHA:<commit>` and checks `/api/health` (`just smoke`). A migration runs before the new code, so make each one safe for the code that is live now: add first, drop in a later deploy.

Before the first deploy, in order (yours to do, not an agent's):

1. `pnpm exec wrangler login`, or a `CLOUDFLARE_API_TOKEN` from your secrets store (`secrets exec --only CLOUDFLARE_API_TOKEN,CLOUDFLARE_ACCOUNT_ID -- just deploy`).
2. `pnpm exec wrangler d1 create __NAME__ --location <region near your users>`, then paste the `database_id` into `wrangler.jsonc`. `just deploy` refuses while it is the placeholder.
3. Add the repo's secrets `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID` only if CI will deploy; this scaffold deploys from your machine.

Secrets come from your instance's sops store and are never committed: `pnpm exec wrangler secret put NAME` takes the value on stdin. Local values go in `.dev.vars` (git-ignored, never deployed).

## Errors

Set the secret `SENTRY_DSN` to any Sentry-compatible tracker's DSN (`pnpm exec wrangler secret put SENTRY_DSN`) and the Worker reports its unhandled errors; unset, nothing is sent and nothing is collected beyond the error, its stack and the release (the commit). To report from the browser too, add `@sentry/react` and a public DSN in a `VITE_` variable.

## Analytics

Marketing analytics: GA4 through Google Tag Manager, defined in `analytics.yaml` and applied with `analytics setup` / `analytics sync` (the google pack) (`docs/DEV-GUIDELINES.md`, "Analytics"). Set the real `domain` before the first `analytics setup`. Marketing events only (sign-up, lead, purchase). Never `analytics publish` without asking.
