# Dev guidelines

Prescriptive. Every project `CLAUDE.md` points here. Deviate in a project only by writing down why in that project's `CLAUDE.md`.

## The two-language rule

Python and TypeScript. Nothing else unless a platform forces it (Swift for a Mac-only app that needs deep OS hooks). Every target below stays inside the two.

## Per language

| Concern         | Python                                          | TypeScript                                                                         |
| --------------- | ----------------------------------------------- | ---------------------------------------------------------------------------------- |
| Version manager | `mise`                                          | `mise`                                                                             |
| Package manager | `uv` — no pip, no poetry                        | `pnpm` — no npm, no yarn                                                           |
| Lint + format   | `ruff check` + `ruff format`                    | `biome`                                                                            |
| Types           | type hints + `pyright`                          | `strict: true`                                                                     |
| Tests           | `pytest`                                        | `vitest` for units; **Playwright** (`@playwright/test`) for end-to-end on web apps |
| Layout          | `pyproject.toml`, `src/`                        | `package.json`, `src/`                                                             |
| One-off scripts | `uv run` with an inline script header (PEP 723) | `pnpm dlx` / `tsx`                                                                 |

## Every brain has

A brain is a folder with its own `CLAUDE.md` and `TASKS.md`, registered in `brains.toml`. `brains-audit` reads each one against this standard and reports what is missing; "not checked" is never shown as a pass.

Every brain:

- `CLAUDE.md` — what this project is, who it is for, how to run it, and a pointer to this repo's `docs/`
- `TASKS.md` — `## Now / ## Next / ## Later / ## Done`, every line one the contracts reader understands (`tasks check`)
- `DECISIONS.md`, `README.md` and `.gitignore`
- in a git repo, a pre-commit secret scan: `gitleaks` in `.git/hooks/pre-commit`, or in the folder `core.hooksPath` names (`.githooks/` here is the one to copy)

A code brain (it has a `package.json`, `pyproject.toml`, `go.mod`, `Cargo.toml`, `Makefile` or `Package.swift`) also has:

- a `justfile` (or `Makefile`) with `setup`, `test`, `lint`, `run`
- an `.editorconfig`
- a CI workflow in `.github/workflows/`, and it is fast CI: a workflow that runs on a push or pull request compares with the last green commit and skips what a change cannot affect (`lib/ci/ci-changes.sh`; see the CI row under "Cross-cutting"). A workflow that runs every job on every push, with no `ci-changes`, `paths-filter` or `if:` on a changes job's output, is a finding: "CI runs everything on every push; see the fast-CI rule". `new-app` gives every scaffold this, with its own copy of the scripts in `.github/ci/` (an app repo stands alone), the pre-commit hook in `.githooks/`, and a README.
- `docs/` in the documentation standard below, started by `docs-build --init`

A brain listed in `brains.toml` whose folder is missing is a finding too.

## Two roots

A tool in `bin/` works with two folders, never one. `CC_PRODUCT` is the release it runs from: `bin/`, `lib/`, `templates/`, `claude/`, `settings/base.json`, `packs/`. The libs find it from their own location, symlinks resolved; the env value is for development. `CC_HOME` is your instance, your own private repo: `machines/<host>.md`, `secrets/secrets.yaml` and `.sops.yaml`, `settings.overlay.json`, `instance.toml`, `packs.toml`, `brains.toml`, `TASKS.md`, `DECISIONS.md`. It comes from the env; the default is `~/claude-computer`.

- A script reads a product file with `cc_product_path <rel>` (bash) or `cc.product_path(...)` (Python), and an instance file with `cc_home_path <rel>` or `cc.home_path(...)`; `cc_machine_file [host]` and `cc.machine_file(host)` name a machine's file. It never joins a root and a name by hand, and never works a root out from `$0` or `__file__`: the one line that loads the lib (`. "$(dirname "$0")/../lib/common.sh"`, or `sys.path.insert(…/"lib")`) is the only exception. `tests/paths.sh` checks it.
- Every test sets `CC_HOME` to a temp dir (`. tests/home.sh`), so none reads or writes a real instance.
- What an instance starts from is under `templates/instance/`: the machine-file example, the secrets README and example, the overlay example, and stubs for `instance.toml`, `packs.toml` and `brains.toml`.

## Secrets

- Values live in the instance's sops store (`docs/SECRETS.md`). Locally, run with `secrets exec --only NAME,… -- <cmd>`, or let `.envrc` (direnv) `eval "$(secrets env --only NAME,…)"`; `.env` files are git-ignored.
- No secret in any `.env` file. `.env.local` holds local, non-secret values only — a local database file, URLs, test-mode keys. A dev server or tool that needs a real key starts under `secrets exec` (a `just run` that does it for you), or gets it from `.envrc`, which loads each key on its own so one not stored yet is reported and skipped (the templates' `.envrc`).
- In deploys: `wrangler secret put`, EAS secrets, GitHub Actions secrets — set from the store under `secrets exec`, never pasted, never committed.

## CLI tools

A deterministic job is a script, not a paragraph in a prompt. `claude-computer tools` lists the tools there are (the product's and yours, each with what it is for; `docs/TOOLS.md` is the product's, generated); `new-tool <name>` makes a new one. The `cli-tool` skill carries the same contract for Claude.

- **One executable file**, in `bin/` of your instance (`$CC_HOME/bin`; the product's own tools are in the product's `bin/`). Python is a PEP 723 `uv run --script` file with the standard library's `argparse`; no Typer, no Rich. It loads `lib/cc.py` for the helpers. Bash is for glue over other commands, on `lib/common.sh`, `shellcheck`-clean and valid in bash 3.2; a script that grows a parser becomes Python.
- **`--help` is the documentation**: the first line says what the tool is for (`name — what it does`), then `Usage:` and `Exit codes:`. `--json` on anything an agent reads back. Output is short, with no colour or tables for decoration.
- **Exit codes** are shared: 0 ok, 1 it ran and found a problem, 2 usage, 3 a dependency is missing, 4 locked, 5 not configured, 75 try later. A check that could not run says "not checked" and never exits as a pass.
- **No prompts.** A change has `--dry-run`; one that needs the user's yes takes `--yes`.
- **Secrets** only through `cc.secret` or `cc_secret`, read where used and never printed (see "Secrets").
- **A tool of a pack** (`packs/<name>/bin/`, `docs/PACKS.md`) follows the same contract, finds the product's `lib/` three folders up, and has its test in `packs/<name>/tests/`, which CI runs with the core's.
- **A test per tool**, `tests/<name>.sh`, plain bash 3.2, offline, in a throwaway `CC_HOME`. In the product, `tests/tools-list.sh` checks that every tool answers `--help` and that `docs/TOOLS.md` is current; in an instance, CI runs the tests a change affects against the newest product release.

## Commits

Conventional commits (`feat:`, `fix:`, `chore:`…), small, one concern each. Never commit a secret; the pre-commit scan is the backstop, not the plan.

## Parallel work

One Claude session per git worktree. Never two sessions in one working tree. `bin/wt <branch>` creates the worktree and opens a session in it.

## Build targets

| Target            | Stack                                                                                                                                                                                                                                                                                      | Deploy                                                                                                                                                                           |
| ----------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Web app, site** | The app-cloudflare pack's three targets. `web`: Vite + React + TanStack Router, a Hono API under `/api/*`, one Worker, D1 through Drizzle. `ssr`: TanStack Start, one Worker, D1. `site`: Astro, static pages, no database. All: Biome, vitest, Playwright, pnpm. Python backend: FastAPI. | `just deploy`: refuses unless CI is green on that commit, applies D1 migrations, `wrangler deploy`, then checks the health route. Python APIs → Fly.io or Railway.               |
| **Mobile app**    | The app-native pack's `mobile`: Expo (React Native, TypeScript) + Expo Router, the starter's own `StyleSheet` styling, Biome, vitest. Native `ios/` and `android/` are generated, never committed.                                                                                         | `just bundle` proves it builds with no account; EAS Build + EAS Submit (an Expo account, and an Apple Developer or Google Play account to ship) are yours                        |
| **CLI / TUI**     | Python: stdlib `argparse`; Textual only for a TUI. TS (`commander`, `ink`) only inside a JS project.                                                                                                                                                                                       | `uv tool install`; PyPI or a private brew tap                                                                                                                                    |
| **Desktop app**   | The app-native pack's `desktop`: Tauri v2 (React + TypeScript front end on Vite; no hand-written Rust), Biome, vitest. Swift/SwiftUI only for Mac-only apps needing deep OS hooks.                                                                                                         | `just build-debug` proves it builds; `just build` makes the `.app` and `.dmg`. Signing with a Developer ID certificate and notarizing (a paid Apple Developer account) are yours |

## Cross-cutting

| Concern                                  | Decision                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| ---------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Database                                 | **SQLite everywhere, in three forms:** a plain file (CLI, Tauri, `expo-sqlite`); **Cloudflare D1** on Workers by default; **Turso** (libSQL) off Cloudflare, for embedded replicas, or on Workers over Turso's HTTP API when each product needs its own database and a local file in development (a portfolio of products made from one template). Same schema and ORM across all three — `drizzle` (TS), `SQLModel` / `sqlite-utils` (Python) — so moving is a connection string. Postgres only if a project outgrows SQLite: Supabase.                                                                                                                                             |
| Auth                                     | `better-auth`, on the same database. Never hand-rolled.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| Product analytics, errors, replay, flags | **Per project; no scaffold wires one in.** Errors: the app-cloudflare scaffolds (`web`, `ssr`, `site`) send a Worker's unhandled errors to crashyard, or any Sentry-compatible tracker, once `SENTRY_DSN` is set as a Worker secret; unset, nothing is sent. We use and recommend **[crashyard](https://github.com/marctorrelles/crashyard)**, a Sentry-compatible error tracker you run on your own Cloudflare account (one Worker, D1 and R2): the Sentry SDKs send to it unmodified, and only the DSN changes. Product analytics, replay and flags: none by default; when a project needs one, add its key as `<service>.<app>` in the secrets store and wire it in that project. |
| Marketing analytics, tags                | **GA4 + Google Tag Manager** on every public site, for acquisition and marketing: traffic, campaigns, conversions, ad attribution. Set up and kept in `analytics.yaml` by `analytics` (the google pack) — see "Analytics" below. Product analytics, if a project wants it, is a separate tool.                                                                                                                                                                                                                                                                                                                                                                                       |
| Domains, DNS                             | Cloudflare. DNS, zones and Access with `cf`, Cloudflare's own CLI (`npm i -g cf`, pinned to one version), under `secrets exec` with the store's token; Workers, D1, R2 and their secrets with `wrangler`. A DNS, zone or Access change asks first.                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| Transactional email                      | Resend                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| Monorepo                                 | `pnpm` workspaces + Turborepo only when web and mobile share code; otherwise one repo per app                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| Containers                               | Docker only for Python services and self-hosted things on a headless box. Not for Workers, Expo or Tauri.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| CI                                       | GitHub Actions runs only what a commit can affect (`lib/ci/`; the fast-CI rule). A `changes` job compares HEAD with the nearest ancestor that has a green `ci` run; only notes or data changed → code jobs skipped, Markdown check runs. No green ancestor, HEAD already green, `gh` failing, nightly or by-hand run → all run. `brains-audit` flags CI that runs everything on every push. Deploy needs `ci-green.sh`: green on that exact commit (so no `paths-ignore`). KEEP beats SKIP; a repo whose code reads Markdown narrows SKIP. Ship: `just deploy` with migrations; `main` push without; tag for releases.                                                               |
| Health check                             | Every deployed web app answers `GET /api/health` (a site, `/health`): `ok`, `version`, `missing` (the names of required bindings and secrets that are not there, never values) and, with a database, `db`; 503 while anything required is missing. The app-cloudflare scaffolds do this, and `just deploy` ends by checking it.                                                                                                                                                                                                                                                                                                                                                      |
| HTTPS                                    | Every public domain sends `http://` to `https://` with a 301 and serves nothing over plain HTTP. On Cloudflare that is the zone's "Always Use HTTPS"; `https-check <domain>…` (the app-cloudflare pack) checks it and `--fix` turns it on. Checked at launch and by `/graduate`. HSTS is a separate, deliberate decision.                                                                                                                                                                                                                                                                                                                                                            |
| Reading secrets                          | Nothing reads a secret at import time: read it where it's used, so builds, tests and type checks run without keys.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |

## Analytics

Two jobs, two tools, and no scaffold sets either up. **Product analytics** (a service chosen per project, if it needs one) is what people do inside the app — features, retention, sessions, flags. **GA4, through Google Tag Manager**, is marketing analytics: where visitors come from, which campaigns and pages bring them, and which of them convert — the numbers ad platforms and marketing reports use. An event belongs in one of them, not both: in-app behaviour goes to the product analytics; GA gets the marketing events below.

**`analytics.yaml` in the project root is the source of truth**, and `analytics` (the google pack) applies it. The IDs it creates are written back into the file, so it is committed with the project.

1. **Set up** (once per site): `analytics init --project "<Name>" --domain <domain>`, then `analytics setup`. It creates — or finds by name and reuses — the GA4 property and web data stream, and a GTM web container with the Google tag on all pages. Accounts default from `~/claude-computer/analytics.defaults.yaml` — copy `analytics.defaults.example.yaml` to that name and fill in your IDs (`analytics accounts` lists them); the file is optional, and an instance commits it. Then add the container to the site: `analytics snippet` prints the tag, or the `@next/third-parties` one-liner for Next.js. **GA loads only through GTM**: if the site has its own `gtag.js` snippet, remove it, or every page view counts twice.
2. **Define events** in `analytics.yaml`. Use GA4's recommended names where one fits (`sign_up`, `login`, `generate_lead`, `begin_checkout`, `purchase`, `share`, `search`); otherwise `verb_object` in snake_case, at most 40 characters. List each event's parameters, and mark the ones that are conversions `key_event: true`. Parameters you want to break reports down by go under `custom_dimensions`. The site sends each event with `window.dataLayer.push({event: '<name>', <param>: …})` at the moment it happens — never from a page load that merely shows a form.
3. **Sync**: `analytics sync` creates what is missing — GA custom dimensions and key events; a data-layer variable per parameter, a trigger and a GA4 event tag per event in GTM — and saves a new container version. **It never publishes.** Check it in GTM's Preview mode against the running site.
4. **Publish**: `analytics publish` makes that version live. It changes what a public site sends to Google, so Claude asks before running it, every time.
5. **Funnels**: name them in `analytics.yaml` as ordered steps (`signup: {steps: [page_view, sign_up]}`; `open: true` for funnels people can enter mid-way). `analytics funnel <name> [--days N]` runs one against GA's Data API. GA's API cannot save a funnel into Explore, so the file is where funnels live — reviewed and versioned like code.
6. **Reports**: likewise, `reports:` in `analytics.yaml` names a set of dimensions and metrics (GA4 Data API names: `sessionDefaultChannelGroup`, `landingPage`, `sessions`, `keyEvents` …), and `analytics report <name> [--days N]` prints it as a table. Every site keeps at least `acquisition` (channel and source → sessions, users, key events) and `landing-pages`.

Consent: every public site gets a cookie banner and GTM's Consent Mode before any of this goes live — denied by default, for every visitor, until they press Allow; Decline keeps it that way, and a "Cookie settings" link in the footer asks again. Before Allow, GA still receives cookieless pings, so a privacy page must not say nothing is sent. PostHog sets device storage too: the same banner gates it (opted out, persistence off, until Allow), or the project uses PostHog's cookieless mode (a project setting).

## Headless browsing

Playwright with its bundled Chromium — for e2e tests, scraping dynamic pages and screenshots. Never `chrome --headless`: Google Chrome is the human's browser (and Claude in Chrome's). From a terminal or a script, use `bin/browse`; in a web app, `@playwright/test`.

Every Playwright on a machine shares one browser cache (`~/Library/Caches/ms-playwright` on macOS), one folder per browser build, and each Playwright version wants its own build. So a project pins `@playwright/test` (or `playwright`) **exactly** — `1.63.0`, not `^1.63.0` — to the fleet's version, the one in `setup-tools.sh` (`PLAYWRIGHT_VERSION`) and `bin/browse`, and then needs no download at all. When the fleet's version moves, every project moves with it; a different version costs about 200 MB per machine. Install browsers with `playwright install chromium`, never `--with-deps` (that is for Linux CI and wants sudo). A new build in the cache is recorded in the machine's file, like any install.

## Documentation

Every project documents itself the same way, so a person and an agent can both find what they need without reading everything.

- **The Markdown is the source of truth**, in `docs/`: `README.md` (the index: reading order and a "Terms used throughout" table) and one `NN-name.md` per topic. Each file starts with YAML front matter: `id`, `title`, `order`, `summary`, `status` (`design`, `provisional`, `stable`), `updated`, `audience`, `depends_on`, `related`, `defines`, `answers`. `answers` lists the questions a document answers, so an agent can decide whether to open it.
- **`docs/AGENTS.md`** states the conventions: one term means one thing; text in backticks is literal; headings are anchors; tables are data (one fact per cell); diagrams are plain text; example code is included from real files (`<!-- include: path -->`), never retyped.
- **`docs-build` generates the rest**, and the generated files are committed so a reader needs no tools: `llms.txt` and `data/manifest.json` and `data/glossary.json` for agents, and `index.html` for people — every document in one offline page with search, contents, dark mode and print styles. It validates as it builds: front matter, `depends_on`/`related`, every link and `#anchor`, stale includes. `docs-build --check` is part of `just lint`.
- **Project-specific checks and data** go in `docs/docs_ext.py` (`SITE`, `validate(ctx)`, `data(ctx)`; see `docs-build --help`) — for example, validating example config files against each other, or extracting a catalogue table into JSON.
- **Client repos** carry a vendored copy (`docs-build --vendor docs` writes `docs/build.py`), because the people who build them don't have `~/claude-computer`.
- **Start one** with `docs-build --init docs --title "<project>"`; `new-app` does it for you.

A file another tool reads by path keeps its name and format — no number, no front matter — and is linked from the index as it is.

`claude-computer` itself keeps its operational formats (machine files, `FLEET.md`, `DECISIONS.md`); `docs-build --view` renders any Markdown tree, front matter or not, into the same kind of page for reading. The session-start hook keeps one for this repo at `~/claude-computer/.docs-view/index.html`.

## Documents as build output

Generate `.docx`, `.xlsx`, `.pptx` and PDFs from code; use LibreOffice headless (`soffice --headless --convert-to pdf`) to convert and check them. Nobody hand-edits a generated document.
