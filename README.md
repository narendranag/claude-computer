<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/diagrams/hero-dark.svg">
  <img alt="A terminal with the three commands of the first hour: one line to install, cd into your instance and start Claude Code to run /setup, then console open. Beside it, what you have after the first hour: a private instance repo, this Mac's map, encrypted secrets, Claude's rules and plugin, a registry of brains, the browser console, and update and rollback." src="docs/diagrams/hero.svg" width="100%">
</picture>

# claude-computer

Claude Code that knows your Mac and every project, with pages to read in your browser, and nothing lost between sessions. [claude-computer.com](https://claude-computer.com)

This template set out to be "a Claude-first Mac setup for a solo developer". Over 1,000+ commits it learned a way of working with Claude across many projects — Claude knows the machine(s) and every project, it gives you easy to read browser-based surfaces coupled with a powerful terminal interface, you keep the decisions, and nothing is lost between sessions. The core has everything a solo dev on one Mac needs in the first hour, and everything else is in opt-in packs.

## The key ideas

- **Mac, Claude and Cloudflare.** Your Mac is where the work happens, Claude Code does it, and Cloudflare is where what you build goes live: Workers, D1 and R2 on one account, with the `app-cloudflare` and `storage` packs.
- **Brains on GitHub.** Every project is a brain: a folder with its own `CLAUDE.md` and `TASKS.md`, a private GitHub repo, listed in `brains.toml`. You start Claude where the work is and it reads what to do there. GitHub is the history and the backup, and your setup is a private repo too.
- **Terminal first, scripts first.** You work with Claude Code in a terminal. Anything deterministic is a script with `--help`, `--json` and an exit code, so Claude runs a tool instead of redoing a job in prose.
- **Pages to read in the browser.** A long job gets a live dashboard, and the console puts what is waiting on you, every task board, this Mac and the running sessions on local pages.
- **You keep the decisions.** Claude asks with a proposed default and carries on; only you answer, accept, park or drop. Anything destructive, touching credentials, costing money or publishing asks first.
- **Nothing lost between sessions.** Six plain files carry the state, each task list has a Resume line, and `/bye` checks nothing is stranded.
- **A small core, opt-in packs.** The core is one Mac's first hour; search, Google, Obsidian, cold storage, Telegram, a start page with a live map of sessions, web and native apps and more machines are packs you add.

## What this assumes

- **macOS.** Apple silicon or Intel. The installer is macOS only.
- **A Claude Max subscription.** All-day sessions are the point, and they outrun anything smaller.
- **Claude Code in auto mode, with ask and deny rules.** A classifier reviews each action, and the product's rules ([`settings/base.json`](settings/base.json)) still ask before a push or a delete and block reading your secrets. Never _bypass permissions_. [`docs/TRUST.md`](docs/TRUST.md) says what that does and does not protect against.
- **A GitHub account.** Your setup lives in a private repo of your own.

## The first hour

One line in Terminal. You type every password and do every login; the installer never asks for a credential.

```bash
/bin/bash -c "$(curl -fsSL https://claude-computer.com/install.sh)"
```

It installs Xcode's Command Line Tools, Homebrew, `gh` and Claude Code, skipping what you already have. Then it installs the product, `claude-computer`, under `~/.local/share/claude-computer`, adds one marked block to `~/.zshrc` and runs `claude-computer setup`. Read it first with `curl -fsSL https://claude-computer.com/install.sh | less`, or add `-- --dry-run` to the line above to see what it would do and change nothing. Flags and the same install by hand: [`docs/INSTALL.md`](docs/INSTALL.md).

`claude-computer setup` makes **your instance**, a private repo at `~/claude-computer`, and wires this Mac to it. Each step says done, skipped, needs you or failed, and it is safe to run again. It names the Mac, checks the Homebrew packages (and installs only after a yes), makes the age key and the encrypted secrets store, writes this Mac's map, links the dotfiles, builds Claude's settings and adds the plugin.

Then hand over:

```bash
cd ~/claude-computer && claude
```

Check the status line reads **⏵⏵ auto mode on** and type `/setup`. It goes through what only you can do: the sign-ins, the paper backup key, FileVault ([`docs/FIRST-PROMPT.md`](docs/FIRST-PROMPT.md)).

**After the first hour you have** a private instance repo, a machine map that `map-check` keeps honest, an encrypted secrets store that Claude never decrypts, Claude's working rules as a plugin, a registry of your projects, the console, and `claude-computer update`.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/diagrams/product-dark.svg">
  <img alt="Two things on one Mac. The product is installed under ~/.local/share/claude-computer: one read-only folder per release, a current link, a previous release kept for rollback, and a bin of wrappers. Your instance is a private repo at ~/claude-computer: the machine record, the encrypted secrets store, your settings overlay, your brains and packs, your tasks and decisions, and your own tools. Update moves the current link, rollback moves it back, and setup makes the instance." src="docs/diagrams/product.svg" width="100%">
</picture>

## The daily loop

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/diagrams/loop-dark.svg">
  <img alt="The daily loop: the SessionStart hook pulls your instance; Claude reads the working rules, the folder's CLAUDE.md and the Resume line; you decide while it works, with long jobs on a dashboard and questions that carry a default; it records the machine file, decisions and tasks, and /bye checks nothing is stranded; the Stop hook commits and pushes. Six plain files carry the state, and the console in your browser reads them." src="docs/diagrams/loop.svg" width="100%">
</picture>

- **Brains.** A folder with its own `CLAUDE.md` and `TASKS.md` is a brain, registered in `brains.toml` (`brains add`). You start Claude in the folder where the work is, and its `CLAUDE.md` says what to do there. `brains-audit` checks each one against the standard in [`docs/DEV-GUIDELINES.md`](docs/DEV-GUIDELINES.md).
- **Tasks.** Each brain keeps `## Now`, `## Next`, `## Later` and `## Done` in its `TASKS.md`; the first line under Now is the **Resume here** step. `tasks list` reads them all.
- **Dashboards.** A task of more than five steps, or over half an hour, gets a live page (`dashboard init`), kept current as steps finish.
- **Questions.** When Claude needs a decision it puts the question on the dashboard with a proposed default and carries on. You answer, accept, park or drop it (`questions`); time passing never applies a default.
- **The console.** `console open` starts a few local pages over those files: what is waiting on you, every dashboard, a task board per brain, this Mac's map and the running sessions. Each button runs one command and shows an Undo. Set Home as your browser's start page ([how](docs/CONSOLE.md#make-home-your-start-page)).
- **Closing.** `/bye` records tasks and decisions, commits, pushes and runs `bye-check`, so the next session, or the same one after a compaction, starts where this one stopped.

## Core and packs

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/diagrams/packs-dark.svg">
  <img alt="The core holds what one Mac needs in its first hour: install, update, rollback and setup; brains, tasks, questions and dashboards; the console; map-check and security-check; an encrypted secrets store; settings-build; notify, session-open and wt; new-app for command-line tools, new-tool and docs-build; and the setup and bye commands. Nine opt-in packs sit beside it, all off until added: research, google, vault, storage, telegram, app-cloudflare, homepage, app-native and fleet, plus your own tools." src="docs/diagrams/packs.svg" width="100%">
</picture>

The core's tools are listed in [`docs/TOOLS.md`](docs/TOOLS.md). A pack is a folder in the release with its own tools, Claude skills, jobs and tests, off until you run `claude-computer pack add NAME`, and `pack remove NAME` undoes it. Nothing is on by default. The core's `new-app` makes a `cli` project; the web, phone and desktop targets are packs. [`docs/PACKS.md`](docs/PACKS.md) has the format.

| Pack             | What it adds                                                                                                                  |
| ---------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| `research`       | Web search, pages as markdown and a headless browser: tavily, exa, firecrawl and browse.                                      |
| `google`         | Google from the command line: gcal, gmail, gdrive, gtasks, and analytics for GA4 and Tag Manager.                             |
| `vault`          | A second brain in Obsidian: vault-setup, the nightly filing, tasks and commitments, transcripts and capture.                  |
| `storage`        | Cold storage in R2: archive-push and archive-pull, camera-ingest, and an encrypted two-way resources-sync.                    |
| `telegram`       | Urgent messages to your phone: tg-send, and the channel `notify --urgent` uses.                                               |
| `app-cloudflare` | Web apps and sites on Cloudflare Workers and D1: new-app web, ssr and site, deploys only on green CI, https-check.            |
| `homepage`       | A start page and a live map: clocks, every brain at a glance, search, and every Claude session with its subagents and cost.   |
| `fleet`          | More than one machine: fleet add, list and check, a read-only probe over ssh, and the Machines list in the console.           |
| `app-native`     | Phone apps on Expo (React Native) and desktop apps on Tauri v2: new-app mobile and desktop, built and tested with no account. |

## With every pack

Add them one at a time, `claude-computer pack add research`, and so on. Each says what it needs before it changes anything: the Homebrew packages, the secrets (you set each one with `secrets set`) and the accounts only you can open. With all nine on, the same Mac does this:

- **Claude reads the web.** It searches with `tavily` and `exa`, turns a page into markdown with `firecrawl`, and opens pages that need JavaScript or a login with `browse`, a headless Chromium.
- **Your calendar, mail and files are commands.** `gcal`, `gmail`, `gdrive` and `gtasks` read and write Google on your own OAuth credentials. Claude writes mail with `gmail draft` and asks before it sends any. `analytics` keeps a site's GA4 and Tag Manager in a file.
- **A second brain files itself.** The vault is an Obsidian folder with jobs on a schedule: captures every five minutes, tasks every hour, a daily note at 06:30, the nightly filing at 04:30, and meeting transcripts as soon as they finish.
- **Nothing old fills the disk.** `archive-push` sends an encrypted archive to R2 and `archive-pull` brings it back, `camera-ingest` takes a card's photos and video, and `resources-sync` keeps an encrypted folder in step every hour.
- **The urgent ones reach your phone.** `notify --urgent` goes to Telegram through a bot of your own; the rest stay in the console.
- **What you build goes live on Cloudflare.** `new-app web`, `ssr` or `site` makes a project on Workers and D1, with CI and a `deploy` that refuses unless CI is green on that commit.
- **Phone and desktop apps too.** `new-app mobile` (Expo) and `new-app desktop` (Tauri v2), built and tested with no store account.
- **The console becomes your start page.** Home gains clocks for the zones you work across, a grid of every brain with its Now count, dashboard and buttons to open it, one search box, and your calendar with the google pack. A live page maps every Claude session around a hub, with its subagents, the messages between sessions and today's cost from `ccusage`. Reading your browser's bookmarks and history is off until you turn it on.
- **More than one machine.** `fleet add` puts another Mac or a headless box in `docs/FLEET.md`, `fleet check` compares it with a read-only probe over ssh, and the console's This Mac page lists every machine. With the homepage pack, the live page also shows each device on your tailnet.

Every pack is a folder in the release you can read first, and `pack remove NAME` takes it off again: its tools, skills and jobs go, and your packages, secrets and machine record stay.

## Updating

```bash
claude-computer update --check   # says whether a newer release exists
claude-computer update           # shows the changelog, asks, runs migrations, checks, then switches
claude-computer rollback         # back to the release before
```

Releases sit side by side and never change, and an update moves one link. No file is merged, and your instance is only touched by a migration the changelog names.

## Principles

- [Scripts over prose](docs/principles/scripts-over-prose.md): a deterministic step is a tool with a `--help` and an exit code.
- [The map is a contract](docs/principles/the-map-is-a-contract.md): each Mac has a record, and `map-check` fails when it drifts.
- [Questions don't stop the work](docs/principles/questions-dont-stop-the-work.md): ask with a default, carry on, and let the human end it.
- [One committer per repo](docs/principles/one-committer-per-repo.md): other sessions edit and tell; they do not commit.
- [Nothing is lost between sessions](docs/principles/nothing-is-lost-between-sessions.md): tasks, a Resume line, `/bye` and a restore after compaction.
- [Ask by consequence](docs/principles/ask-by-consequence.md): destructive, credentials, money and publishing always ask.
- [Fast CI](docs/principles/fast-ci.md): run only what a commit can affect, and deploy only on green.
- [Files over databases](docs/principles/files-over-databases.md): six plain files, each with one writer and a test.
- [Packs, not features](docs/principles/packs-not-features.md): the core is the first hour, and the rest is opt-in.

## Read next

- [`docs/INSTALL.md`](docs/INSTALL.md) and [`docs/FIRST-PROMPT.md`](docs/FIRST-PROMPT.md): the installer and the first session.
- [`docs/CONSOLE.md`](docs/CONSOLE.md): the pages, their buttons and why they are safe.
- [`docs/CONTRACTS.md`](docs/CONTRACTS.md): the six files.
- [`docs/SECRETS.md`](docs/SECRETS.md): the secrets store, and every secret the tools expect.
- [`docs/TRUST.md`](docs/TRUST.md): what the guard rails are, and are not.
- [`docs/DEV-GUIDELINES.md`](docs/DEV-GUIDELINES.md): how projects are built.
- [`docs/TEMPLATE-DECISIONS.md`](docs/TEMPLATE-DECISIONS.md) and [`CHANGELOG.md`](CHANGELOG.md): why it is built this way, and what changed.
- [`docs/WHY.md`](docs/WHY.md): why the author built it.
- [`CONTRIBUTING.md`](CONTRIBUTING.md) and [`SECURITY.md`](SECURITY.md): contributing, and reporting a security problem (privately, never an issue).

---

MIT licensed. claude-computer is an independent open-source project. It is not affiliated with, endorsed by or sponsored by Anthropic. Claude and Claude Code are trademarks of Anthropic, PBC.
