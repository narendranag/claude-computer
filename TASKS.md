# Tasks — claude-computer

<!-- Format (shared by every brain):
     one `- [ ]` per task; optional `📅 YYYY-MM-DD` due date and `#tags`.
     Tasks change here, through this brain. bin/tasks-sync copies them into the vault read-only. -->

## Now

- [ ] Release v0.9.0: the release PR (CHANGELOG with "Migrating from 0.8", `install.sh` VERSION, `.template-version`), then the tag and the website sync, each on the owner's word. #release
- [ ] v0.10, step 1 — hygiene in the instance (lands there, on a branch, reviewed by its own session): `instance.toml` read through `cc.config()` / `cc_config` (name, GitHub login, domains, hosts, endpoints, roots), so shared files carry no instance values and a port becomes a copy. #v0.10 #hygiene
- [ ] v0.10, step 2 — the path map: `UPSTREAM.toml` classes every tracked path as `core`, `pack:<name>`, `instance`, `vendored` or `private-content`; a test fails on an unclassed path, and `/upstream` refuses an `instance` one. #v0.10 #hygiene
- [ ] v0.10, step 3 — `upstream-diff` (files ahead of the template; weekly in `tools-check`, shown in `/review`) and `upstream-lint` (a private denylist built from `instance.toml`, run as a pre-push hook in the template clone; template CI checks only generic patterns). #v0.10 #hygiene
- [ ] v0.10, step 4 — the public-repo guard: a scripted commit or push refuses a public repo unless told otherwise. #v0.10 #hygiene

## Next

- [ ] Upstream the CI rule (2026-11-28): bring `templates/_shared/scripts/ci-changes.sh`, the six template workflows' `changes`/`docs` jobs, the `new-app` desktop --swift overlay line, `tests/ci-changes.sh` and the DEV-GUIDELINES CI row from the instance (`~/claude-computer`, commits ae3d0a0..4d06f8b and d5174b2) here as one generic PR with `/upstream`; no instance-specific paths or names. #ci
- [ ] v0.10 — packs: `packs/<name>/` with `PACK.toml` (needs: secrets, Brewfile lines, accounts; jobs; CLAUDE.md tool lines; depends-on) and its own `bin/`, `skills/`, `commands/`, `templates/`, `tests/`; the instance's choice in `packs.toml`; `pack list|add|remove|doctor`. An existing instance starts with every pack on, so nothing changes for it. #v0.10 #packs
- [ ] v0.10 — `template-pull` applies the core and the enabled packs and reports the rest as skipped. #v0.10 #packs
- [ ] v0.10 — move into packs: `vault` (memory graph, transcripts, commitments), `fleet` (Tailscale, a second machine, headless boxes), `storage` (archive, camera, resources), `google` (gmail, gcal, gtasks, gdrive), analytics, research. #v0.10 #packs
- [ ] v0.10 — `/setup` for one Mac first, asking only for GitHub and Claude and for any other account when a pack needs it; the README rewritten around the first hour. #v0.10 #setup
- [ ] v0.10 — a neutral starter `DESIGN.md` and the one fixed dashboard design, replacing the designer model. Tokens accepted 2026-11-29: the fixed design's token names with plain-grey neutrals (light `--bg #f4f4f5`, `--card #ffffff`, `--ink #18181b`, `--muted #62626a`, `--line #d9d9de`; dark `--bg #111113`, `--card #1c1c1f`, `--ink #ececef`, `--muted #93939b`, `--line #2c2c31`), the usual state colours, neutral shadows, no accent; every text pair ≥ 4.5:1. #v0.10 #design
- [ ] v0.10 — fresh-instance test in CI: make an instance, run `/setup`'s non-interactive steps, `pack add` each pack, run the tests. #v0.10 #ci
- [ ] Commit trailer `Upstream: candidate|no|soak-until YYYY-MM-DD` for the instance; a small port monthly, a release every 4–6 weeks. #hygiene

## Later

- [ ] v0.11 — working well with Claude: `brains.toml` (path, layer, purpose), the brain standard and `brains-audit`, `bye-check` and `/bye`, file-based dashboards with `questions`, a basic `morning` with a brain summary contract (`state/summary.json`), `new-tool` and the cli-tool contract, `lean`, the delegation agents, the shell-hygiene and compact-restore hooks, the `DESIGN.md` mechanism, a core `notify` with backends. #v0.11
- [ ] v0.12 — app stack packs, not before the soak ends 📅 2026-12-18: `app-cloudflare` (new-app web/ssr/site, the stack skills, errors with any Sentry-compatible DSN, Cloudflare helpers, health checks) and `app-native` (Expo, desktop); optionally a Claude Code plugin marketplace for the skill-only packs. #v0.12
- [ ] v0.13 — the `sessions` pack: an adapter (list, open, state) with herdr first and tmux second, a briefed `session-open`, startup spaces, a slim sessions console. #v0.13
- [ ] v0.14 — personal ops: a `people` pack, a start page with bookmarks and an example config, `later`, commitments park and nudge, more `notify` backends. #v0.14

## Done
