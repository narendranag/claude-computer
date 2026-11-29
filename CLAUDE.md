# claude-computer — the fleet brain

You are the operator for this user's machines. This repo is the shared brain for every machine they manage. It is cloned at `~/claude-computer` on every active (manager) machine.

## Every session, in this order

1. **Identify this machine.** Run `scutil --get LocalHostName` (macOS) or `hostname -s` (Linux). Call the result `<host>`.
2. **Read `machines/<host>.md`.** If it does not exist, this is a new machine: stop and run `/setup`.
3. **Read `docs/FLEET.md`** for every other machine, its role and how to reach it.
4. **Pull before acting.** The SessionStart hook runs `git pull --rebase --autostash`. If it failed (offline, conflict), say so before changing anything under `docs/`.
5. **Push after changing `docs/`.** Commit as `[<host>] <what changed>` and push. The Stop hook does this if you forget; do not rely on it.

## Ownership

- A machine writes only its own `machines/<host>.md`, plus the file of any headless box it changed.
- After changing a headless box, also copy its file onto the box at `/etc/claude-computer/machine.md`.
- `docs/DECISIONS.md` is append-only. Every entry: `- [<host>] [YYYY-MM-DD] <decision> — <why>`.
- Fleet-wide files (`bin/`, `claude/`, `settings/`, `Brewfile*`, `docs/DEV-GUIDELINES.md`) change rarely and deliberately. Say so in the commit.

## The map is a contract

`machines/<host>.md` records what is installed, running, listening and scheduled. After any system change (install, service, port, launchd job, key), update the file in the same session. `bin/map-check` diffs reality against it; drift is a bug.

## Rules

- **Scripts over prose.** If it is deterministic, it belongs in `bin/`. Slash commands orchestrate scripts; they never reimplement them.
- **Secrets live only in `secrets/secrets.yaml`, sops-encrypted.** Scripts read them through `cc_secret`/`cc.secret`; Claude never decrypts. A human writes them with `bin/secrets set`. Never write a secret into any other file, a commit, the map, or a message.
- **Ask first** before anything destructive (delete, overwrite, force-push, reformat, `rclone sync`/`bisync --resync`), anything that touches credentials, and anything that costs money.
- **Nothing managed implicitly.** A machine not in `docs/FLEET.md` is out of scope until the user adds it.
- **Deferred work goes in `TASKS.md` under `## Later`.** Do not lose it in conversation.
- **Tell the user when you finish something long:** `bin/tg-send "<what>"`.
- **Delegate to Sonnet and Haiku subagents** (owner's rule, 2026-11-07): work that can be delegated or run in parallel goes to a subagent with `model: "sonnet"` (building, editing, research, reviews) or `model: "haiku"` (mechanical lookups, searches, bulk reformatting). This session keeps the decisions, the conversation with the owner, and the review of what comes back. Detail: `claude/RULES.md` (the plugin's working rules).

## Where things are

| Path                                          | What                                                                                                      |
| --------------------------------------------- | --------------------------------------------------------------------------------------------------------- |
| `bin/`                                        | every script; run any with `--help`                                                                       |
| `lib/common.sh`                               | the `cc_*` helpers and `EX_*` exit codes every bash script sources                                        |
| `lib/contracts.py`, `docs/CONTRACTS.md`       | readers and writers for the six files the console reads, and what each one is                             |
| `bin/brains`, `bin/tasks`, `bin/notify`       | the registry, the task list across brains (and its writes), and the notify log: one of the six each       |
| `bin/console`, `docs/CONSOLE.md`              | the local console: pages and Undo-able buttons over the six files, on `127.0.0.1` only; `console open`    |
| `bin/session-open`, `lib/sessions.py`         | open Claude in a folder in a herdr tab or tmux window, with a brief; list running sessions                |
| `bin/questions`                               | the questions your sessions ask: you answer, accept, park or drop them, and the session reads its inbox   |
| `bin/bye-check`                               | is this brain safe to close: nothing unsaved or unpushed, and a Resume line; `/bye` runs it               |
| `bin/brains-audit`                            | every brain against the brain standard (`docs/DEV-GUIDELINES.md`): files, scan hook, fast CI              |
| `lib/cc.py`, `lib/google_auth.py`             | the same for the `uv run --script` scripts; Google OAuth                                                  |
| `claude/`                                     | the plugin Claude Code installs — `RULES.md`, hooks, slash commands, skills, three agents                 |
| `settings/base.json`                          | the product's settings; `settings-build` adds your overlay and writes `~/.claude/settings.json`           |
| `.claude-plugin/marketplace.json`             | the marketplace that lists the plugin in `claude/`                                                        |
| `Brewfile`, `Brewfile.dev`, `Brewfile.server` | packages, layered by role                                                                                 |
| `install.sh`                                  | the one-liner: the tools, then the product, then `claude-computer setup`; `docs/INSTALL.md` explains it   |
| `tests/`                                      | what CI runs beyond shellcheck — `install-dry-run.sh` and `install-product.sh` drive `install.sh`         |
| `setup-tools.sh`                              | what Homebrew can't install — runtimes, Playwright, Agent Reach, VS Code extensions                       |
| `vscode-extensions.txt`                       | the extension list `setup-tools.sh vscode` installs, and `map-check` diffs                                |
| `dotfiles/`                                   | shell, prompt, terminal, git — linked by `/setup`                                                         |
| `macos-defaults.sh`                           | `defaults write` for a new Mac                                                                            |
| `templates/`                                  | scaffolds for new apps and for the other brains (vault, archive, camera, resources)                       |
| `.githooks/`                                  | the gitleaks pre-commit scan and the pre-push CI gate; enabled with `git config core.hooksPath .githooks` |
| `docs/FIRST-PROMPT.md`                        | what to type in Claude after the installer: `/setup`                                                      |
| `docs/DEV-GUIDELINES.md`                      | how every project is built                                                                                |
| `docs/SECRETS.md`                             | every secret the scripts expect, how to get each value, and the age keys                                  |
| `templates/instance/`                         | what a new instance starts from: machine, secrets and overlay examples, the `.toml` stubs                 |
| `docs/FLEET.md`                               | index of machines                                                                                         |
| `docs/DECISIONS.md`                           | append-only decision log                                                                                  |
| `docs/TEMPLATE-DECISIONS.md`                  | why the template is built this way; supersede it in `docs/DECISIONS.md`                                   |
| `machines/` (in `CC_HOME`)                    | one file per machine, in your instance, not the product                                                   |
| `CHANGELOG.md`                                | what changed between template versions                                                                    |
| `UPSTREAM`                                    | the template's URL, used by `/setup` and `/upstream` to set the fetch-only remote                         |
| `.template-version`                           | the template release this instance is on; `bin/template-pull` reads and updates it                        |
