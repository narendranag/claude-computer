# __NAME__

<!-- /new-app replaces this stub. Keep it short: what, for whom, how to run it. -->

**What:** _one sentence_
**For:** _me / family / public_
**Target:** web

## Context

- Your instance (`$CC_HOME`) holds your machines, secrets and decisions. How every project is built: `docs/DEV-GUIDELINES.md` in the claude-computer product. Deviations are listed below with the reason.
- Tasks: `TASKS.md` in this folder. Decisions: `DECISIONS.md`.

## Stack

Next.js + Tailwind + shadcn/ui (TypeScript). API in route handlers; Hono on Workers if API-only; FastAPI if the backend is Python.

Deviations from DEV-GUIDELINES: _none_

## Run

`just setup` · `just run` · `just test` (vitest) · `just e2e` (Playwright, bundled Chromium) · `just lint` · `just preview` · `just deploy`

## Deploy

Cloudflare Workers through OpenNext (`@opennextjs/cloudflare`): `just preview` runs the production build under Cloudflare's runtime, `just deploy` builds and deploys (`wrangler.jsonc`, `open-next.config.ts`). Plain `wrangler deploy` cannot run Next.js. Vercel is the alternative.

Secrets come from your instance's sops store: `secrets exec --only NAME,… -- <cmd>` locally (or `.envrc` + direnv with `secrets env`), and into deploy targets with the platform's secret command. Never committed, never in a `.env`.

## Analytics and errors

None yet. When this project needs a hosted service, keep its key in the secrets store (`secrets set <name>.<field>`, which a person runs) and name it in `.envrc`; never in a file.

Marketing analytics: GA4 through Google Tag Manager, defined in `analytics.yaml` and applied with `analytics setup` / `analytics sync` (the google pack) (`docs/DEV-GUIDELINES.md`, "Analytics"). Set the real `domain` before the first `analytics setup`. Marketing events only (sign-up, lead, purchase); in-app behaviour goes to the product analytics you choose. Never `analytics publish` without asking.
