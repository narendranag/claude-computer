---
description: Start a new project — decide the target, scaffold it, write its brain
argument-hint: "[short description of the idea]"
---

The idea: $ARGUMENTS

1. **Ask, in one message** (skip what the idea already answers): what it does in one sentence, who it is for (me / family / public), and which target — **web**, **ssr** or **site** (the app-cloudflare pack), **mobile** or **desktop** (the app-native pack), **cli** — per `~/claude-computer/docs/DEV-GUIDELINES.md`. Propose the target you think fits and why. Propose a lowercase-dash name.
2. **Scaffold** with `~/claude-computer/bin/new-app <type> <name> --dry-run`, show me the steps, then run it for real. It creates a **private** GitHub repo; say so before running.
3. **Write the brain** in the new repo, replacing the template stubs:
   - `CLAUDE.md`: what and for whom, the stack chosen and any deviation from DEV-GUIDELINES with the reason, how to run/test/deploy, pointer to `~/claude-computer/docs/`.
   - `TASKS.md`: a first `## Now` of three to five concrete tasks to reach something runnable.
   - `DECISIONS.md`: the target choice and why.
4. Analytics and error reporting are per project: no scaffold wires one in. The `web`, `ssr` and `site` scaffolds (the app-cloudflare pack) report unhandled errors to any Sentry-compatible tracker once `SENTRY_DSN` is set as a Worker secret (`pnpm exec wrangler secret put SENTRY_DSN`); unset, nothing is sent. Traffic and marketing events on a public site are GA4 + Tag Manager, through `analytics` (the google pack). If it needs more (product analytics, say), name the service in the project's `DECISIONS.md` and the secret to add as `<service>.<name>` — I run `secrets set` in a terminal, and the app reads it through `.envrc` with `eval "$(secrets env --only NAME=<service>.<name>)"` (direnv), or its dev command runs under `secrets exec --only NAME=<service>.<name> -- <cmd>`.
5. If the vault pack is on, run `tasks-sync` so the vault hub appears. Commit, push, and tell me the path and repo URL.

**Set up, then stop.** This session builds the skeleton only: the scaffold, the repo, and the brain above. Plans, research, drafts and code are the project's own work, done in a session started in it (`cd <path> && claude`). Write them into `## Now` instead of doing them here.
