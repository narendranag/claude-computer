# Contributing

This repo is the product. You use it by installing it (the README's first hour), not by forking it: your own data and tools live in your instance, and releases arrive with `claude-computer update`. Fork it only to send a change back. The parts that are genuinely general get better with other people's machines behind them, so pull requests are welcome.

## Setting up

```bash
git clone <your fork of this repo> && cd <the clone>
git config core.hooksPath .githooks   # gitleaks scans every commit; commits fail without it. Pushes run the CI checks for what changed
brew install gitleaks shellcheck jq sops age   # what the checks need
```

**A clone of this repo is not an instance.** It is public, and an instance holds a map of your machines, so the two never share a folder: the installer puts the product, a read-only copy of a release, under `~/.local/share/claude-computer`, and `claude-computer setup` makes your instance, a small private repo of your own, at `~/claude-computer`. The installer creates and clones no repo. To run your own checkout as the product, tag it and install from it: `./install.sh --source . --to v1.0.0-dev --pre`. [`docs/INSTALL.md`](docs/INSTALL.md) has the rest.

Before opening a pull request, run what CI runs:

```bash
shellcheck bin/* lib/*.sh lib/ci/*.sh *.sh tests/*.sh .githooks/* claude/hooks/*.sh packs/*/bin/* packs/*/tests/*.sh
bash -n <each of those>
./tests/install-dry-run.sh          # install.sh's tool phases and its plan, through simulated machines, on stubs
./tests/install-product.sh          # install.sh's product phase for real: the product, the ~/.zshrc block, the handover, in a throwaway HOME
./tests/secrets.sh                  # bin/secrets on real sops and age, throwaway keys (brew install sops age)
./tests/settings-build.sh           # bin/settings-build: base + overlay into ~/.claude/settings.json, in a temp HOME
./tests/plugin-layout.sh            # claude/ as a plugin: one version, hooks.json, RULES.md under its size cap, the agents, compact-restore
./tests/release.sh                  # the release markers: one version in install.sh, .template-version and plugin.json; the CHANGELOG headings and links; each fault caught
./tests/bye-check.sh                # bin/bye-check on throwaway repos: clean, dirty, unpushed, stash, no upstream, nested, the Resume line
./tests/pre-push.sh                 # the pre-push hook, on a throwaway repo with stubbed shellcheck and uvx
./tests/ci-lib.sh                   # lib/ci/ci-lib.sh: the config, the environment over it, and what counts as content
./tests/ci-changes.sh               # lib/ci/ci-changes.sh: which commits need the code jobs, on stubbed gh
./tests/ci-green.sh                 # lib/ci/ci-green.sh: the deploy gate, on a bare origin and stubbed gh
./tests/ci-sync.sh                  # bin/ci-sync and lib/ci/compose.sh: a project brought to the current CI version, its config kept, an app in a subfolder
./tests/test-change.sh              # lib/ci/test-change.sh: the Test-change: trailer, per commit
./tests/ci-shard.sh                 # lib/ci/shard.sh: every test in exactly one of CI's shards, a new one picked up
./tests/skills.sh                   # every plugin and pack skill: valid front matter, and in step with the document it is built from
./tests/agents-testing.sh           # the implementer agent's testing block matches docs/TESTING.md word for word
./tests/scaffold-pre-push.sh        # a scaffold's .githooks/pre-push on a throwaway repo, stubbed tools
./tests/scaffold-cli-budget.sh      # the cli scaffold's per-file test budget over pytest's junit, and a real pytest run
./tests/ci-check.sh                 # bin/ci-check on a stubbed gh and local health URLs
for t in packs/*/tests/*.sh; do "$t"; done  # each pack's own tests (packs/<name>/tests/), offline
./tests/design.sh                   # claude/DESIGN.md and the dashboard's stylesheet: same tokens, text at 4.5:1
./tests/docs-links.sh              # README, the principle pages, TRUST, INSTALL and FIRST-PROMPT: every link, image and anchor resolves, the story is word for word
./tests/paths.sh                    # CC_PRODUCT and CC_HOME: found through symlinks, overridable, no script finding a root itself
./tests/claude-computer.sh          # bin/claude-computer: install, update, rollback, doctor on a throwaway data folder and a stub claude
./tests/setup.sh                    # claude-computer setup: instance, remote, secrets, dotfiles, brains; throwaway HOME, stub gh and claude, real age and sops
./tests/first-hour.sh               # the first hour on a Mac: install, a new zsh, setup, doctor, update, rollback; throwaway HOME, real Claude Code, age and sops (CI runs it on macOS)
jq -e . settings/base.json templates/instance/settings.overlay.example.json .claude-plugin/marketplace.json claude/.claude-plugin/plugin.json claude/hooks/hooks.json
ruff check lib docs/diagrams
npx prettier --check README.md CONTRIBUTING.md SECURITY.md TASKS.md 'docs/**/*.md'
```

CI (`.github/workflows/ci.yml`) does exactly this on every push. The `pre-push` hook runs the slice of it that covers what you are pushing, so you find out before CI does: shellcheck and `bash -n` on the shell scripts you changed, ruff on the Python, and the `tests/<name>.sh` (or `tests/<name>-dry-run.sh`) of every `bin/<name>`, `install.sh`, `setup-tools.sh`, hook or test you touched; a change under `lib/` runs every test. It checks the commits being pushed in a temporary worktree, not your working tree, and a push that only changes docs runs nothing. `git push --no-verify` skips it when you mean to. CI runs only what a commit can affect. A `changes` job (`lib/ci/ci-changes.sh`) compares the commit with the nearest earlier commit on the branch that already has a green run, and a commit that only touches notes (`TASKS.md`, `README.md`, `CONTRIBUTING.md`, `SECURITY.md`, `docs/`) runs the `docs` job alone: the Prettier check above. Everything else, and every first push of a branch, runs the lot; so does a by-hand run from the Actions tab. `CHANGELOG.md`, the commands and the templates are code, not notes, because tests and the installer read them. The tests run in four parallel shards (`shard 1` to `shard 4` in the workflow), dealt out by `lib/ci/shard.sh` from `tests/*.sh` and `packs/*/tests/*.sh` and the seconds each takes in `lib/ci/test-weights.txt`; a new test needs no line anywhere, it gets the default weight and lands in one shard, and `tests/ci-shard.sh` proves none is dropped or run twice. List a test in the weights file only when it is heavy, and bump it when it grows. A `tests` job waits for the shards and is the one check to require: it passes when they were skipped and fails when any shard failed. Caches (uv, the pinned sops, age and gitleaks binaries, Prettier's npx download) are keyed on their versions, so a pin bump downloads them again once. A push under `packs/<name>/` also runs that pack's tests, `tests/packs.sh` and `tests/plugin-layout.sh` in the `pre-push` hook. Some `bin/` scripts are Python behind a `uv run --script` shebang rather than bash; the workflow sorts them out by shebang, so a new script needs no wiring.

## The rules the code follows

**Scripts over prose.** If a step is deterministic, it belongs in `bin/` as a script with a `--help` block and an exit code — not in a slash command, a `CLAUDE.md` paragraph, or a README instruction. Slash commands orchestrate scripts; they never reimplement them. A PR that adds a paragraph telling Claude to do something deterministic will get asked to add a script instead.

**bash 3.2.** macOS ships bash 3.2 and a new machine has nothing newer when setup starts. No associative arrays, no `mapfile`, no `${x^^}`. Process substitution and `[[ ]]` are fine. Anything that wants more should be Python with a `uv run --script` header.

**`lib/common.sh`.** Source it; use `cc_die`, `cc_need`, `cc_info`, `cc_confirm`, `cc_secret`, `cc_curl` and the `EX_*` exit codes rather than rolling your own. Consistent exit codes are what lets slash commands and hooks react to failures: `EX_FAIL` 1, `EX_USAGE` 2, `EX_DEPS` 3, `EX_LOCKED` 4, `EX_CONFIG` 5, and `EX_TEMPFAIL` 75 for "try later" (offline, a service busy), which a scheduled job can retry without alarming anyone. A script that commits or pushes into a repo other than its own calls `cc_refuse_public_repo <dir>` (`cc.refuse_public_repo(dir)` in Python) first.

**No secret on a command line, ever.** Not in `curl`, not in `security`, not in a URL. `ps` is readable by every process on the machine. `cc_curl` and `cc_sops_set` show the pattern.

**No personal data.** No real hostnames, usernames, email addresses, IP addresses, Tailscale names or chat IDs — in code, in docs, in examples, in test fixtures. Use `example-laptop`, `<person>`, `you@example.com`. `gitleaks` catches keys; it does not catch your home address.

**Markdown is Prettier-formatted.** `npx prettier --write <file>`.

## Testing a change to `claude-computer setup`

`claude-computer setup` (`bin/claude-computer`, its steps in `lib/cc_setup.py`) is the hardest thing here to test, because it is the one thing that changes a machine: it makes your instance, links dotfiles into `$HOME` and builds Claude's settings. `/setup` is only the short command that runs it and walks you through what a script cannot do. Do it in this order:

1. `./tests/setup.sh`. It runs the real command against a throwaway product, data folder, `$HOME` and instance, a stub `gh` (repo creation goes to a local bare repo), a stub `claude`, and the real `age` and `sops` on throwaway keys: a fresh run, a second run that changes nothing, a refused `CC_HOME`, an adopted instance, a public remote, a signed-out `gh`, `--no-dotfiles`, and the brains offered in a terminal. Add a case for every step you change. Never point it, or a try of your own, at your real `$HOME`: set `HOME`, `CC_HOME`, `CC_DATA`, `CLAUDE_CONFIG_DIR` and `SOPS_AGE_KEY_FILE` to a temporary folder first.
2. Read the output of a run as a stranger who has just installed the product. Each step says done, skipped, needs you or failed, and "Needs you" must say what to type.
3. `./setup-tools.sh --dry-run`, `./macos-defaults.sh --dry-run`, `./bin/new-app --dry-run <type> <name>` for the pieces beside it.
4. `./tests/first-hour.sh`, on a Mac: the whole first hour in a throwaway `$HOME`, with the real `claude`, `age` and `sops`, a new `zsh -ic` for every command after the install, an update to a second release and a rollback. It is the `first-hour` job in CI, on a macOS runner; it stops unless `$HOME` is the throwaway one and `gh` is signed out in it. `CC_FIRST_HOUR_STUB_CLAUDE=1` swaps a stub for Claude Code if you have none.
5. A spare Mac or a fresh user account if you have one. Say in the PR which of these you actually did — "ran the test and read a sample run" is a fine and honest answer.

## What's wanted

- **Other cameras.** `camera-ingest` (the storage pack) now reads `CC_CAMERA_EXTS`, but the date and frame-number parsing has only met a handful of bodies. Sidecars, dual-card setups and cameras that name files differently are all open.
- **Linux.** `lib/common.sh` already branches for it and `bin/schedule` refuses outright. Systemd user timers in place of launchd, and an honest account of what does not translate, would make headless boxes first-class.
- **Other tools' equivalents.** Not everyone uses sops, Tailscale, R2, Obsidian or Ghostty. A clean second implementation behind the same script interface — another secret backend behind `cc_secret`, S3 instead of R2 — is more useful than an argument about which is better.
- **Slash commands and scheduled jobs** you found you needed and the template does not have.
- **Corrections.** Anywhere the README claims more safety than the code delivers, say so. The "What this does not protect against" paragraph exists because of exactly that kind of note.

## What's not

Renaming things, restructuring the folder layout, or swapping a default because you prefer another one. The defaults are opinionated on purpose and the reasoning is in [`docs/TEMPLATE-DECISIONS.md`](docs/TEMPLATE-DECISIONS.md) — if a decision is wrong, argue with the reason recorded there. In your own instance, change whatever you like and record why in your `docs/DECISIONS.md`.

## Pull requests

One change per PR. Conventional commit subjects (`fix:`, `feat:`, `docs:`, `ci:`). Add a line under `## [Unreleased]` in `CHANGELOG.md`. Say what you tested and what you only reasoned about — this repo runs commands on people's machines, and a guess presented as a test is worse than an untested patch.

Security problems do not go in a pull request: see [`SECURITY.md`](SECURITY.md).

## The `claude-computer` command

`bin/claude-computer` installs releases of the product side by side under `~/.local/share/claude-computer` (`CC_DATA` moves it), switches between them, and checks the wiring: `install`, `update` (`--check`, `--to`, `--yes`), `rollback`, `doctor`, `version`, `setup` (makes or adopts your instance and wires this Mac to it); `pack` comes later. A release is the tag's files, checked out read-only; `current` is a link to one of them, switched in one step; every tool of the current release has a small wrapper in the data folder's `bin/`. `update` shows the CHANGELOG between the two releases, runs the migrations for them on your instance, checks the new release, and only then switches, so a failure leaves you on the release you had. `claude-computer --help` has the rest; `tests/claude-computer.sh` runs all of it against a local source repo and a stub `claude`.

A release that needs something changed in an instance carries a script, `migrations/vX.Y.Z.sh`: [`migrations/README.md`](migrations/README.md) is the contract (one script per release, idempotent, gets `CC_HOME`, non-zero exit aborts the update).

## Releasing

For the maintainer. A release is one PR, then a tag, then the website:

1. `CHANGELOG.md`: `## [Unreleased]` becomes `## [X.Y.Z] — YYYY-MM-DD` above a fresh empty `## [Unreleased]`, with a `### Migrating from <previous>` section for anything an instance must do by hand; update the compare links at the bottom (`[Unreleased]` runs from `vX.Y.Z` to `HEAD`, and `[X.Y.Z]` is new).
2. `.template-version` → `vX.Y.Z`, `VERSION` in `install.sh` → `X.Y.Z`, and `version` in `claude/.claude-plugin/plugin.json` → `X.Y.Z` (Claude Code caches the plugin per version, so an update is only seen when it changes). `tests/release.sh` and `tests/plugin-layout.sh` fail until they agree, and `tests/release.sh` also checks the CHANGELOG's headings and links. The plugin's version is the release: `claude-computer update` moves Claude Code's plugin to it. A pack's version is its own, in `PACK.toml` and its plugin's `plugin.json`, and moves only when the pack changes.
3. If an instance has to change, add `migrations/vX.Y.Z.sh` and say in the `### Migrating from <previous>` section what it does. Most releases need none.
4. Open the PR; CI must be green (`bash lib/ci/shard.sh --all` lists every test the shards run, and `tests/first-hour.sh` is its own job). Squash-merge it.
5. After the merge, the maintainer tags it: `git tag vX.Y.Z <merge commit> && git push origin vX.Y.Z`. A tag is what makes a release: `claude-computer update` installs the newest `vMAJOR.MINOR.PATCH` tag, and `install.sh` does the same on a new Mac. Never tag before the PR is merged.
6. The website follows: sync it to the release, preview it, and the maintainer deploys it.
