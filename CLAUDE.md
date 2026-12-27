# claude-computer — the product

This repository is the product itself: the tools, the Claude Code plugin and the installer. You are working on it, not in an instance of it. An instance (a person's own folder of machine records, secrets, settings and projects) is made from `templates/instance/` by `claude-computer setup` and has its own `CLAUDE.md`; this file is not that one.

## Two roots

- **`CC_PRODUCT`** is the release a tool runs from: a read-only folder under `~/.local/share/claude-computer/releases/<tag>`, which `claude-computer update` and `rollback` move between with the `current` link. A tool finds it from its own location. Nothing writes into it, and nothing assumes it is a git checkout.
- **`CC_HOME`** is the instance, `~/claude-computer` by default. A tool reads the product's files from `CC_PRODUCT` and the person's data from `CC_HOME`, and never mixes the two (`docs/DEV-GUIDELINES.md`, "Two roots").

Run from a checkout of this repository, the checkout is the product. Tests point both roots at throwaway folders.

## Rules for changes

- **Scripts over prose.** Anything deterministic is a tool in `bin/` (or a pack's `bin/`): one file, `--help`, `--json`, the shared exit codes from `lib/common.sh` and `lib/cc.py`. The contract is the `cli-tool` skill; `new-tool` makes one.
- **bash 3.2, or Python through `uv run --script`.** A new Mac has nothing newer when setup starts: no associative arrays, no `mapfile`, no `${x^^}`.
- **Secrets live only in an instance's encrypted store**, read through `cc_secret` or `cc.secret`. Never write one into this repo, a test or a message.
- **Nothing personal lands here:** no hostnames, names, email addresses, client names or paths under a real home. Fixtures and examples use `example.com`, `example.invalid` and made-up hosts.
- **One change per PR**, conventional commits, a line under `## [Unreleased]` in `CHANGELOG.md`.

## Where things are

| Path                              | What                                                                                                                                                              |
| --------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `bin/`, `docs/TOOLS.md`           | the core's tools; `claude-computer tools` lists them and yours, and `docs/TOOLS.md` is generated from it                                                          |
| `packs/`, `docs/PACKS.md`         | optional tools and skills, one folder each (`PACK.toml`, `bin/`, `plugin/`, `tests/`); `claude-computer pack add NAME` turns one on                               |
| `claude/`                         | the `operator` plugin: `RULES.md`, hooks, slash commands, skills, agents                                                                                          |
| `.claude-plugin/marketplace.json` | the marketplace at the repo root; it lists `claude/` and each pack's `plugin/`                                                                                    |
| `settings/base.json`              | the product's settings; `settings-build` adds the instance's overlay and writes `~/.claude/settings.json`                                                         |
| `lib/`                            | `common.sh`, `cc.py`, and the Python behind `setup`, `pack`, the console, sessions and the dashboard                                                              |
| `lib/ci/`                         | `shard.sh` (lists this repo's tests), `test-weights.txt`, and the CI scripts projects and instances use                                                           |
| `install.sh`, `setup-tools.sh`    | the one-liner (tools, then the product, then `claude-computer setup`) and what Homebrew can't install                                                             |
| `Brewfile`, `Brewfile.extras`     | the core's packages; extras are taste, offered by setup                                                                                                           |
| `dotfiles/`, `macos-defaults.sh`  | shell, prompt, terminal and git settings linked by setup; `defaults write` for a new Mac                                                                          |
| `templates/`                      | scaffolds for new apps and the other brains; `templates/instance/` is what an instance starts from                                                                |
| `migrations/`                     | a script per release that must change an instance (usually none); `migrations/README.md` is the contract                                                          |
| `tests/`                          | every test; they run on your Mac, not on GitHub: this repository has no CI workflow                                                                               |
| `.githooks/`                      | the secret scan, and the pre-push gate that runs the checks covering what you push                                                                                |
| `docs/`                           | `INSTALL.md`, `FIRST-PROMPT.md`, `DEV-GUIDELINES.md`, `CONTRACTS.md`, `CONSOLE.md`, `SECRETS.md`; `TEMPLATE-DECISIONS.md` says why the defaults are what they are |
| `CHANGELOG.md`                    | what changed between releases                                                                                                                                     |
| `.template-version`, `UPSTREAM`   | the release this checkout is (`vX.Y.Z`), and the product's repository URL, which `claude-computer` and `setup` read                                               |
| `.template`                       | marks this repository as the product: the pre-commit hook refuses machine files and secrets here                                                                  |

## How to test

- No CI runs on GitHub for this repository; the tests run locally. `bash lib/ci/shard.sh --all` lists every test; run each one (`bash tests/<name>.sh`, and `packs/*/tests/*.sh`). `tests/first-hour.sh` is the first hour on a Mac, in a throwaway `HOME`, and runs on its own.
- `lib/ci/shard.sh N TOTAL` lists one shard's tests, to run the suite in parallel.
- The pre-push hook (`git config core.hooksPath .githooks`) runs the checks that cover what you push: shellcheck, `bash -n`, `ruff check` at a pinned version and the tests of each script you changed. `git push --no-verify` bypasses it, and nothing on GitHub catches what it would have, so run the full list before a pull request.
- Markdown is formatted with Prettier 3.6.2; old sections of `CHANGELOG.md` are not reformatted.
- `CONTRIBUTING.md` has the full list, and how to test a change to `claude-computer setup` safely.

## Releasing

`CONTRIBUTING.md`, "Releasing": bump the version in three files, turn `[Unreleased]` into the release heading, merge, then the maintainer tags and the website follows. `tests/release.sh` fails until the markers agree. Never tag a release yourself.
