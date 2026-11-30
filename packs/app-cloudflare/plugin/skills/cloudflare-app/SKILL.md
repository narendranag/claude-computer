---
name: cloudflare-app
description: Build, run and ship a web app or site on Cloudflare Workers with the app-cloudflare pack — pick web, ssr or site, scaffold it with `new-app`, run it locally, deploy only on green CI, read /api/health, set secrets, add a domain and check HTTPS. Use whenever a task starts, changes, deploys or debugs a web app or site, touches a `wrangler.jsonc`, runs `new-app web|ssr|site`, hits a refused deploy, or needs a hostname for a Worker, even if the word Cloudflare is not used.
---

# Web apps and sites on Cloudflare Workers

The pack gives three starting points and one way to ship them. Each is a Worker; none needs a server of your own.

| Need                                                        | Target | Stack                                                                                  |
| ----------------------------------------------------------- | ------ | -------------------------------------------------------------------------------------- |
| An app behind a login, or anything with an API: the default | `web`  | Vite, React, TanStack Router and a Hono API under `/api/*`, one Worker, D1 and Drizzle |
| Public pages that must be rendered on the server            | `ssr`  | TanStack Start on one Worker, D1 and Drizzle                                           |
| Content and marketing, no database                          | `site` | Astro built to static files; a route that runs code sets `prerender = false`           |

All three have Biome, vitest, Playwright (its own Chromium) and pnpm. A Python backend or a container does not belong here.

## Start one

```sh
new-app web <name> --dry-run
new-app web <name>
cd <name> && just setup
```

If it says to turn on the pack: `claude-computer pack add app-cloudflare`. The scaffold writes its files with no network; `just setup` installs the packages. It makes a private repo, so say so before running without `--no-remote`. `/new-app` wraps this and writes the real `CLAUDE.md`.

## The recipes every project keeps

`just setup`, `run`, `test`, `lint`, `e2e`, `e2e-full`, `preview`, `deploy`, `smoke`; `web` and `ssr` add `migrate`. Local mode is wrangler's: the app runs in workerd with a local D1, secrets from a git-ignored `.dev.vars`, never from a tracked file.

Before you write or change a test, load the `testing` skill. Each scaffold has a `unit` vitest project (`test/*.test.ts`), `web` and `ssr` an `integration` project on a real local D1 (`test/integration/`, see the `d1` skill), and every one a `@critical` Playwright spec with axe checks (`e2e/critical.spec.ts`). `just test` runs every project and enforces the per-file time budgets; `just e2e-full` runs the whole E2E suite in Chromium and WebKit the way a deploy does. CI runs the `@critical` tests only.

## Deploy

`just deploy` is the only way to production:

1. `.github/ci/ci-green.sh --clean` refuses on a dirty tree, or unless the `ci` workflow succeeded on this exact commit. Push, wait for CI, run it again. Never edit the gate out or deploy around it.
2. `scripts/e2e-deploy.sh` runs the full E2E suite in deploy mode: a fresh server on its own port, Chromium and WebKit, one suite at a time on the machine. A commit that passed is stamped (by commit and Playwright version), so a retried deploy, or one with only content since, does not run it again; `just e2e-full` runs it ahead of time and stamps it. A failing suite stops the deploy.
3. The build; for `web` and `ssr`, the D1 migrations (see the `d1` skill); then `wrangler deploy --var GIT_SHA:<commit> --var E2E_STATUS:<result>`.
4. `just smoke`: `GET /api/health` (`/health` in `site`) must answer `"ok":true`. `SMOKE_URL` names the address; without it the workers.dev one the deploy printed.

**Never pass `--skip-e2e`** (`just deploy --skip-e2e`): it is the owner's alone, like `--no-verify`. The script refuses it when `CLAUDECODE` is set, and a deploy that skipped the suite makes the health route say `"e2e": "skipped"`, which `ci-check` reports. If the suite fails, read the trace in `test-results/` and fix the cause; never retry it into passing or raise retries.

A deploy ships to real users: ask the person before the first one and before any migration that drops or rewrites data. Roll back code with `wrangler rollback`.

Before the first deploy, each the person's own step: `wrangler login` or a token (`secrets exec --only CLOUDFLARE_API_TOKEN,CLOUDFLARE_ACCOUNT_ID -- just deploy`), and for `web` and `ssr` the D1 database and its id in `wrangler.jsonc`. `just deploy` refuses while that id is still the placeholder.

## Health

The health route answers `{ ok, version, missing, db }` (`site`: no `db`), plus `"e2e": "skipped"` when the deploy skipped the E2E suite. `missing` holds the names of required bindings and secrets that are absent, never a value; any miss, or a database that does not answer, makes it 503. The lists are `REQUIRED_BINDINGS` and `REQUIRED_SECRETS` in the health file: add a name when the app starts to need one, and add it to the test. There is no fallback value for a missing secret and no local-only code path in production: unset means unhealthy.

## Secrets and errors

A secret is set with `pnpm exec wrangler secret put NAME` (value on stdin), from your secrets store; it is not written to a file, a commit or a message. Prefer a binding (D1, R2, Queues) to a secret wherever one exists.

`SENTRY_DSN` is the one optional secret: any Sentry-compatible tracker's DSN. Unset, nothing is reported; set, the Worker reports its unhandled errors with the release (the commit) and collects nothing about the visitor. A DSN can only send events.

## Domain and HTTPS

Add the domain to the Worker in the Cloudflare dashboard (Workers, the Worker, Settings, Domains and routes), then check it:

```sh
https-check <domain>
```

It passes when `http://` answers 301 or 308 to `https://`. `https-check --fix <domain>` turns on "Always Use HTTPS" for the zone with the stored token (`cloudflare.api_token`); ask before using `--fix`.
