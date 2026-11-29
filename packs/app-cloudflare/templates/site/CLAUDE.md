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

`just setup` · `just run` (http://localhost:4321) · `just test` · `just e2e` · `just lint` · `just preview` · `just deploy`

## Health

`GET /health` answers `{ ok, version, missing }`: `missing` names each required binding or secret that is not there (names, never values), and the status is 503 while anything is missing. The list is `REQUIRED_BINDINGS` and `REQUIRED_SECRETS` in `src/lib/health.ts`: add a name there when the site starts to need one, with a test.

## Deploy

`just deploy` refuses unless the `ci` workflow is green on this exact commit and the tree is clean (`.github/ci/ci-green.sh`); push, wait for CI, run it again. Then it builds, runs `wrangler deploy --var GIT_SHA:<commit>` and checks `/health` (`just smoke`).

Before the first deploy (yours to do, not an agent's): `pnpm exec wrangler login`, or a `CLOUDFLARE_API_TOKEN` from your secrets store (`secrets exec --only CLOUDFLARE_API_TOKEN,CLOUDFLARE_ACCOUNT_ID -- just deploy`). Set `site` in `astro.config.mjs` to the real address. For a custom domain, add it to the Worker in the Cloudflare dashboard, then `https-check <domain>`.

Secrets come from your instance's sops store and are never committed: `pnpm exec wrangler secret put NAME` takes the value on stdin. Local values go in `.dev.vars` (git-ignored, never deployed).

## Errors

Set the secret `SENTRY_DSN` to any Sentry-compatible tracker's DSN (`pnpm exec wrangler secret put SENTRY_DSN`) and `src/lib/report.ts` sends the Worker routes' unhandled errors there; unset, nothing is sent. It sends only the error, its stack and the release (the commit), and is wired into `/health`; call `report(err, env)` in any route you add. The pages are static files and never fail on the server.

## Analytics

Marketing analytics: GA4 through Google Tag Manager, defined in `analytics.yaml` and applied with `analytics setup` / `analytics sync` (the google pack) (`docs/DEV-GUIDELINES.md`, "Analytics"). Set the real `domain` before the first `analytics setup`. Marketing events only (sign-up, lead, purchase). Never `analytics publish` without asking.
