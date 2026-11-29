# claude-computer — the operator

You are the operator for this user's Mac. One Mac is the default: this repo is that Mac's brain, its map and its tools. More machines come with the `fleet` pack (`claude-computer pack add fleet`): then `docs/FLEET.md` lists them and each has a record in `machines/`. Without the pack, no other machine exists as far as you are concerned.

## Every session, in this order

1. **Identify this machine.** Run `scutil --get LocalHostName` (macOS) or `hostname -s` (Linux). Call the result `<host>`.
2. **Read `machines/<host>.md`.** If it does not exist, this is a new machine: stop and run `/setup`.
3. **With the fleet pack on** (`packs.toml` lists `fleet`), **read `docs/FLEET.md`** for every other machine, its role and how to reach it. Without the pack there is nothing to read: this Mac is the only machine.
4. **Pull before acting.** The SessionStart hook runs `git pull --rebase --autostash`. If it failed (offline, conflict), say so before changing anything under `docs/`.
5. **Push after changing `docs/`.** Commit as `[<host>] <what changed>` and push. The Stop hook does this if you forget; do not rely on it.

## Ownership

- A machine writes only its own `machines/<host>.md`. With the fleet pack, it also writes the file of any headless box it changed, and after changing one it copies that file onto the box at `/etc/claude-computer/machine.md` (ask first: that is a write on the box).
- `docs/DECISIONS.md` is append-only. Every entry: `- [<host>] [YYYY-MM-DD] <decision> — <why>`.
- Product-wide files (`bin/`, `claude/`, `settings/`, `Brewfile*`, `docs/DEV-GUIDELINES.md`) change rarely and deliberately. Say so in the commit.

## The map is a contract

`machines/<host>.md` records what is installed, running, listening and scheduled on a machine. After any system change (install, service, port, launchd job, key), update the file in the same session. `bin/map-check` diffs reality against it; drift is a bug. For another machine (fleet pack), `fleet check <host>` diffs its ports and scheduled jobs against a read-only probe and says "not checked" for the rest.

## Rules

- **Scripts over prose.** If it is deterministic, it belongs in `bin/`. Slash commands orchestrate scripts; they never reimplement them.
- **Secrets live only in `secrets/secrets.yaml`, sops-encrypted.** Scripts read them through `cc_secret`/`cc.secret`; Claude never decrypts. A human writes them with `bin/secrets set`. Never write a secret into any other file, a commit, the map, or a message.
- **Ask first** before anything destructive (delete, overwrite, force-push, reformat, `rclone sync`/`bisync --resync`), anything that touches credentials, and anything that costs money.
- **Nothing managed implicitly.** Only this Mac is in scope. With the fleet pack, a machine not in `docs/FLEET.md` is out of scope until the user adds it (`fleet add`); its ssh user comes from `~/.ssh/config`, never a guess.
- **Deferred work goes in `TASKS.md` under `## Later`.** Do not lose it in conversation.
- **Tell the user when you finish something long:** `bin/notify "<what>"` (`--urgent` when you are blocked or something broke; the telegram pack carries it to the phone).
- **Delegate to Sonnet and Haiku subagents** (owner's rule, 2026-11-07): work that can be delegated or run in parallel goes to a subagent with `model: "sonnet"` (building, editing, research, reviews) or `model: "haiku"` (mechanical lookups, searches, bulk reformatting). This session keeps the decisions, the conversation with the owner, and the review of what comes back. Detail: `claude/RULES.md` (the plugin's working rules).

## Where things are

| Path                                          | What                                                                                                              |
| --------------------------------------------- | ----------------------------------------------------------------------------------------------------------------- |
| `bin/`, `docs/TOOLS.md`                       | every tool and what it is for: `claude-computer tools` lists the product's and yours; `new-tool <name>` makes one |
| `packs/`, `docs/PACKS.md`                     | optional tools and Claude skills you turn on with `claude-computer pack add NAME`                                 |
| `lib/common.sh`                               | the `cc_*` helpers and `EX_*` exit codes every bash script sources                                                |
| `lib/contracts.py`, `docs/CONTRACTS.md`       | readers and writers for the six files the console reads, and what each one is                                     |
| `docs/CONSOLE.md`, `lib/sessions.py`          | the local console's pages and buttons; the herdr and tmux backends that open sessions                             |
| `lib/cc.py`                                   | the same for the `uv run --script` scripts                                                                        |
| `claude/`                                     | the plugin Claude Code installs — `RULES.md`, hooks, slash commands, skills, three agents                         |
| `settings/base.json`                          | the product's settings; `settings-build` adds your overlay and writes `~/.claude/settings.json`                   |
| `.claude-plugin/marketplace.json`             | the marketplace that lists the plugin in `claude/`                                                                |
| `Brewfile`, `Brewfile.dev`, `Brewfile.server` | packages, layered by role                                                                                         |
| `install.sh`                                  | the one-liner: the tools, then the product, then `claude-computer setup`; `docs/INSTALL.md` explains it           |
| `tests/`                                      | what CI runs beyond shellcheck — `install-dry-run.sh` and `install-product.sh` drive `install.sh`                 |
| `setup-tools.sh`                              | what Homebrew can't install — runtimes, Playwright, Agent Reach, VS Code extensions                               |
| `vscode-extensions.txt`                       | the extension list `setup-tools.sh vscode` installs, and `map-check` diffs                                        |
| `dotfiles/`                                   | shell, prompt, terminal, git — linked by `/setup`                                                                 |
| `macos-defaults.sh`                           | `defaults write` for a new Mac                                                                                    |
| `templates/`                                  | scaffolds for new apps and for the other brains (vault, archive, camera, resources)                               |
| `.githooks/`                                  | the gitleaks pre-commit scan and the pre-push CI gate; enabled with `git config core.hooksPath .githooks`         |
| `docs/FIRST-PROMPT.md`                        | what to type in Claude after the installer: `/setup`                                                              |
| `docs/DEV-GUIDELINES.md`                      | how every project is built                                                                                        |
| `docs/SECRETS.md`                             | every secret the scripts expect, how to get each value, and the age keys                                          |
| `templates/instance/`                         | what a new instance starts from: machine, secrets and overlay examples, the `.toml` stubs                         |
| `docs/FLEET.md` (in your instance)            | the other machines, with the fleet pack: `fleet add`, `fleet list`, `fleet check`                                 |
| `docs/DECISIONS.md`                           | append-only decision log                                                                                          |
| `docs/TEMPLATE-DECISIONS.md`                  | why the template is built this way; supersede it in `docs/DECISIONS.md`                                           |
| `machines/` (in `CC_HOME`)                    | this Mac's record, and one per other machine with the fleet pack; in your instance, not the product               |
| `CHANGELOG.md`                                | what changed between template versions                                                                            |
| `UPSTREAM`                                    | the template's URL, used by `/setup` to set the fetch-only remote                                                 |
| `.template-version`                           | the template release this instance is on; `bin/template-pull` reads and updates it                                |
