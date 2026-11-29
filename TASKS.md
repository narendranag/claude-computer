# Tasks — claude-computer

<!-- Format (shared by every brain):
     one `- [ ]` per task; optional `📅 YYYY-MM-DD` due date and `#tags`.
     Tasks change here, through this brain. bin/tasks-sync copies them into the vault read-only. -->

## Now

- [ ] **Resume here:** step 4: packs (`packs/<name>/PACK.toml`, `pack list|add|remove|doctor`), with fast CI in each pack's generated files (setup's packages step is done). #1.0

## Next

- [ ] 1.0 — `new-app mobile` and `desktop` against the real generators, once with network: install, lint, test, build, and fix what breaks (`web`, `ssr` and `site` were proven on 2026-11-30: a real `pnpm install`, typecheck, lint, test, build, and `/api/health` answering 200 in local workerd). #1.0 #build
- [ ] 1.0 — the README and the diagrams (`docs/diagrams/render.py`) still describe the 0.x fork-and-pull flow: rewrite with step 5 (the words). #1.0 #docs
- [ ] 1.0, step 4 — packs, what is left: app-native (mobile and desktop scaffolds). The machinery, research, google, vault, storage, telegram, app-cloudflare and fleet are in. #1.0 #packs
- [ ] 1.0, step 5 — words: README and site open with the story (below), then the first hour and the daily loop; product docs in a neutral voice, plus one short "why I built this" page in the author's; the first page says the assumptions (macOS, a Claude Max subscription, auto mode with ask and deny rules); one short page per principle; 1.0 released, site synced. Name and domain stay. #1.0 #docs
      Story: This template set out to be "a Claude-first Mac setup for a solo developer". Over 1,000+ commits it learned a way of working with Claude across many projects — Claude knows the machine(s) and every project, it gives you easy to read browser-based surfaces coupled with a powerful terminal interface, you keep the decisions, and nothing is lost between sessions. The core has everything a solo dev on one Mac needs in the first hour, and everything else is in opt-in packs.

## Later

- [ ] Study the fleet again from 2026-11-29: new decisions and commits, ranked lessons, then tasks here; monthly. #study
- [ ] Before 1.0: the owner runs the first hour on a clean macOS account. #1.0

## Done

- [x] 1.0 — PostHog claims left over: `claude/commands/new-app.md` and the DEV-GUIDELINES Analytics row now say what is true: analytics and error reporting are per project; the app-cloudflare scaffolds report errors to any Sentry-compatible tracker when `SENTRY_DSN` is set; the google pack has GA4 through `analytics`. #1.0 #docs
- [x] 1.0 — setup's missing pieces: a `packages` step after the remote (the core `Brewfile`, `setup-tools.sh`, `macos-defaults.sh`, each shown, confirmed and run on its own; `--packages yes|no|check`), a core `Brewfile` cut to the first hour with the rest in `Brewfile.extras`, offered separately; Tailscale and other accounts are packs'. #1.0 #setup
- [x] 1.0, step 4 — `fleet` pack: `fleet add|list|check`, `fleet-probe` (POSIX sh, read-only, over `ssh <alias> sh -s`), `map-check --probe`, `/machine-add`, the skill `fleet`, and Machines on the console's This Mac page from `summary/fleet.json`; the root `CLAUDE.md` and `RULES.md` say one Mac is the default. #1.0 #packs ✅ 2026-11-30 On `upstream/1.0-fleet`.
- [x] 1.0, step 4 — `app-cloudflare` pack (no soak wait; owner, 2026-11-29): `new-app web|ssr|site` on Workers + D1, `just deploy` only on green CI for that commit, a health route that names what is missing (503 while it is), errors to any Sentry-compatible DSN, `https-check`, the `cloudflare-app` and `d1` skills; the Next.js + OpenNext scaffold is gone. #1.0 #packs ✅ 2026-11-30 On `upstream/1.0-app-cloudflare`.
- [x] Drop from the product: `jina`, `library-push`, `feeds-sync`, `project-import`, `new-client` (later, a people pack), the dashboard designer. #1.0 ✅ 2026-11-29
- [x] 1.0, step 3 — building: `new-tool` and the tool contract (one-file `uv run --script` + argparse, replacing Typer + Rich), the CLAUDE.md tool list tested against the tools, CI runs only what a commit affects, `notify` with a macOS default; "not checked" is never a pass. #1.0 #build Merged as #50 (scaffolds to the standard, fast CI, cli on argparse) and #51 (`new-tool`, the `cli-tool` skill, `claude-computer tools` and `docs/TOOLS.md`, the instance's CI).
- [x] 1.0 — fast CI as a product standard (owner, 2026-11-29): `lib/ci/ci-changes.sh` (compare with the last green ancestor, not the parent; notes run only the Markdown check; nightly and by-hand runs check everything) and `lib/ci/ci-green.sh` (deploy only on green CI for that exact commit), adopted in this repo's own CI first; every CI file the product generates (`new-app` scaffolds, `new-tool`, packs) uses them; the DEV-GUIDELINES CI row states the rule (done); `brains-audit` flags a brain whose CI runs everything on every push (done, on `upstream/1.0-brains-audit`). #1.0 #ci Done in #35 (this repo), #48 (`brains-audit`), #50 (scaffolds), #51 (the instance); packs inherit it in step 4.
- [x] 1.0 — the `new-app` scaffolds meet the brain standard: each needs a `README.md` and a fast-CI workflow (`templates/_shared/ci` holds only a README); `brains-audit` on a fresh scaffold finds nothing. #1.0 #build Merged with step 3 PR B.
- [x] 1.0, step 2 — the console, in the core: one small local server (this Mac only) with Home (waiting on you, each brain's Now tasks and dashboard, links; used as the browser's start page, set by hand), Dashboards, Tasks (a board per brain, edits checked against a checksum), This Mac (the map and the last checks), and Sessions (herdr or tmux through one adapter: live sessions, open a briefed session from a task or question, blocked-session alerts, cost). One fixed design; every action a CLI call with an Undo. #1.0 #console Merged as #47 (read-only pages) and #49 (actions with Undo, Sessions, `session-open`, the blocked watch, the login job; clicked through in Chrome).
- [x] 1.0, step 2 — the six files, fixed and tested: `brains.toml` (the one registry; a folder scan only suggests additions), `TASKS.md`, `.dashboard/state.json` v1, a `summary.json` per brain or pack (counts, errors, freshness), the machine record, `notify.jsonl`. #1.0 #console Merged as #44 (`lib/contracts.py`, `brains`, `tasks`, `notify`, `dashboard check`).
- [x] 1.0, step 2 — the method: a brains registry, the brain standard and `brains-audit`; `questions` with four endings and a proposed default, never a timeout; `bye-check`, `/bye` and a compact-restore hook; the three subagents the fleet uses — `implementer` (Sonnet: multi-file work from a settled plan), `mechanic` (Haiku: mechanical edits whose check is written first), `scout` (Haiku, read-only lookups) — each handing back a DECISION NEEDED block instead of guessing, with model aliases (`sonnet`, `haiku`) rather than pinned IDs, and the delegation rule (brief: goal, files, limits, report; the main session reviews what comes back); the global rules rewritten for a stranger (ask by consequence, dated pre-approvals, one committer per shared repo). #1.0 #method Merged as #45 (`questions`), #46 (`bye-check`, `/bye`, compact-restore, the three agents, `RULES.md`) and #48 (`brains-audit`, the standard; a fresh instance passes it).
- [x] 1.0, step 2 — the console's read-only pages: Home, Dashboards, Tasks, This Mac, `/state.json`. Merged as #47.

- [x] 1.0, step 2 — carry in the two ready branches: `upstream/guard-tempfail` (public-repo guard, exit code 75) and `upstream/fixed-design` (one dashboard design, a neutral `DESIGN.md` with a contrast test). #1.0 #method Merged as #38 and #39.
- [x] 1.0, step 1 — skeleton: split the product (tools, helpers, Claude's side, packs; installed at a pinned release, never edited) from the instance (a private repo with the map, tasks, decisions, `instance.toml`, `packs.toml`, the settings overlay, the secrets store and the user's own tools). #1.0 #skeleton
- [x] 1.0, step 1 — the installer puts the product in its own folder and links its tools onto the user's PATH; one `update` command shows the changelog, then moves to the new release; no file merging. #1.0 #skeleton
- [x] 1.0, step 1 — the same repo is a Claude Code plugin marketplace: skills, commands, agents and hooks ship as a versioned plugin; the global rules come from a SessionStart hook (under 10,000 characters); permissions stay in the instance's overlay. #1.0 #skeleton
- [x] 1.0, step 1 — `/setup` makes the instance: the private repo, the age key and secrets store, the map of this Mac, the overlay; only GitHub and Claude asked for. A fresh-instance test runs it non-interactively in CI. #1.0 #skeleton
- [x] 1.0 step 1 merged 2026-11-29: #36 plugin layout (`operator`), #37 CC_PRODUCT/CC_HOME, #40 `claude-computer`, #41 installer, #42 `setup`, #43 first-hour CI on macOS; also #35 fast CI, #38 public-repo guard, #39 fixed dashboard design. #1.0

- [x] v0.9.0 released: #34 merged, tagged 2026-11-29; the site stays on 0.8 until 1.0. #release
- [x] The field study of the fleet since 0.8 and the renewal plan; the owner chose 1.0 on main, the hybrid distribution, both ready branches held for 1.0 (2026-11-29). #study
