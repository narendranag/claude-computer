# Tasks — claude-computer

<!-- Format (shared by every brain):
     one `- [ ]` per task; optional `📅 YYYY-MM-DD` due date and `#tags`.
     Tasks change here, through this brain. bin/tasks-sync copies them into the vault read-only. -->

## Now

- [ ] Release v0.9.0: PR #34, then the tag and the website sync, each on the owner's word. #release
- [ ] v0.10 — a "try later" exit code (75) in the shared table (`lib/common.sh`, `lib/cc.py`, the cli-tool contract), for offline and busy services; a scheduled check's exit 1 is a report, not a failed job. #v0.10 #core
- [ ] v0.10 — the fixed dashboard design and a neutral starter `DESIGN.md` replace the designer model (`claude-global/agents/dashboard-designer.md` goes). Tokens accepted 2026-11-29: the fixed design's token names with plain-grey neutrals (light `--bg #f4f4f5`, `--card #ffffff`, `--ink #18181b`, `--muted #62626a`, `--line #d9d9de`; dark `--bg #111113`, `--card #1c1c1f`, `--ink #ececef`, `--muted #93939b`, `--line #2c2c31`), the usual state colours, neutral shadows, no accent; every text pair ≥ 4.5:1, checked by a test. #v0.10 #design

## Next

- [ ] v0.10 — questions don't stop the work: `dashboard question` with a proposed default and `--hold` for anything that publishes, spends, deletes or touches credentials; a `questions` tool with four endings (answer, accept, park, drop) and an inbox the session acts on; never resolved by a timeout. #v0.10 #core
- [ ] v0.10 — three pinned subagents (a builder for multi-file work from a plan, a mechanic for edits whose check is written first, a read-only scout), each handing back a DECISION NEEDED block instead of guessing; the global CLAUDE.md says when to delegate and that the main session reviews what comes back. #v0.10 #core
- [ ] v0.10 — session end as a check: `bye-check` (uncommitted, unpushed, stashed, in nested repos too; a Resume line in TASKS.md) and `/bye`; a `compact-restore` hook that re-prints the Resume line and open tasks after a context compaction. #v0.10 #core
- [ ] v0.10 — public-repo guard: a scripted commit or push refuses a public repo, or one whose visibility can't be read, unless an override says it is meant to be public; a helper in both libs and a test with a stubbed `gh`. #v0.10 #core
- [ ] v0.10 — rules in the global CLAUDE.md, each with its why: ask first by consequence (destructive, credentials, money, public), pre-approvals narrow, named and dated in the settings overlay; one session owns commits in a shared repo; no `cd dir &&` chains or tools by full path (they defeat the permission rules). A warn-only hook for the shell rule waits until it proves itself. #v0.10 #core
- [ ] v0.10 — scripts over prose, enforced: `new-tool <name>` scaffolds a one-file tool with `--help`, `--json`, the shared exit codes, its test and its CI step; a test that the CLAUDE.md tool list matches `bin/`. The CLI stack in `docs/DEV-GUIDELINES.md` and `templates/cli/` moves with it, from Typer + Rich to the one-file `uv run --script` + `argparse` contract. #v0.10 #core
- [ ] v0.10 — a check that cannot run reports "not checked", never a pass (`map-check`, `security-check`); findings remembered across runs as open, fixed or back, with a known state for an accepted exception. #v0.10 #core
- [ ] Upstream the CI rule (2026-11-28): CI runs only the jobs a commit can affect (a `changes` job, everything when there is no green baseline, the deploy gate kept), in this repo's workflow and the app templates' — written fresh for the template, not copied. #ci
- [ ] Before every push: run the denylist lint on the outgoing range (no names, hosts, domains, emails or home paths). #hygiene

## Later

- [ ] v0.11 — slim core and packs: `packs/<name>/` with `PACK.toml` (needs: secrets, Brewfile lines, accounts; jobs; CLAUDE.md tool lines; depends-on) and its own `bin/`, `skills/`, `commands/`, `templates/`, `tests/`; the instance's choice in `packs.toml`; `pack list|add|remove|doctor`; `template-pull` applies the core and enabled packs and reports the rest as skipped; an existing instance starts with every pack on. #v0.11 #packs
- [ ] v0.11 — into packs: `vault` (memory graph, transcripts, commitments), `fleet` (Tailscale, a second machine, headless boxes), `storage` (archive, camera, resources), `google`, analytics, research. #v0.11 #packs
- [ ] v0.11 — `/setup` for one Mac, asking only for GitHub and Claude and for any other account when a pack needs it; a brains registry (`brains.toml`: path, layer, purpose) with the brain standard and `brains-audit`; the README rewritten around the first hour; a fresh-instance test in CI. #v0.11 #setup
- [ ] v0.12 — app stack packs, not before the soak ends 📅 2026-12-18: `app-cloudflare` (new-app web/ssr/site, deploy only on green CI for that commit, a health route that names what is missing, no fallback secret, errors to any Sentry-compatible DSN), replacing Next.js + OpenNext in `new-app`, `templates/web/` and `docs/DEV-GUIDELINES.md` and `app-native` (Expo, desktop, a minimum-version contract); optionally a Claude Code plugin marketplace for the skill-only packs. #v0.12
- [ ] v0.13 — the `sessions` pack: an adapter (list, open, state) with herdr first and tmux second, a briefed `session-open`, startup spaces, a slim sessions console. #v0.13
- [ ] v0.14 — personal ops: a `people` pack, a start page with bookmarks and an example config, `later`, commitments park and nudge, a morning brief that reads each brain's published summary, core `notify` with backends. #v0.14
- [ ] Study the fleet again from 2026-11-29: new decisions and commits, ranked lessons, then tasks here. Monthly. #study

## Done

- [x] The rebuild plan as tasks; the field study of the fleet since v0.8.0 (2026-11-29). #study
