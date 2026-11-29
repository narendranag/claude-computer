# Changelog

All notable changes to this template. Instances pin a tag and pull improvements through an `upstream` remote when they choose.

Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versioning: [SemVer](https://semver.org/).

## [Unreleased]

### Added

- **CI runs only what a commit can affect.** A new `changes` job (`lib/ci/ci-changes.sh`) compares the commit with the nearest earlier commit on the branch that already has a green `ci` run and is an ancestor, and skips the code jobs when only notes or data changed since; a `docs` job always runs a pinned Prettier check of the notes. No green ancestor, the commit already green, `gh` failing, or a scheduled or by-hand run: everything runs. `lib/ci/ci-green.sh <commit>` is the matching deploy gate: exit 0 only if the `ci` workflow is green on that exact commit. A repo sets what counts as notes with `CI_SKIP` and `CI_KEEP` (KEEP wins). `tests/ci-changes.sh` covers both on throwaway repos and a stub `gh`; `docs/DEV-GUIDELINES.md`, `CONTRIBUTING.md` and `templates/_shared/ci/README.md` describe the rule and what a scaffold needs to adopt it. The workflow now needs `permissions: actions: read`.

### Changed

- **Claude's side is a Claude Code plugin, and the repo root is its marketplace.** `claude-global/` becomes `claude/` (`.claude-plugin/plugin.json`, `commands/`, `agents/`, `hooks/` with a `hooks/hooks.json` that names every hook through `${CLAUDE_PLUGIN_ROOT}`, `skills/`), listed by `.claude-plugin/marketplace.json` at the root. The plugin's `version` is the product's; `tests/plugin-layout.sh` fails when it, `.template-version` and `install.sh` disagree. Hooks are no longer in the settings file, and nothing is linked into `~/.claude`: `/setup` builds the settings and runs `claude plugin marketplace add` and `claude plugin install operator@operator --scope user`. Slash commands from the plugin are namespaced (`/operator:inbox`); `/setup` still works as `/setup` inside the template's own folder.
- **The working rules arrive from a hook.** `claude-global/CLAUDE.md` is now `claude/RULES.md` (no `{{placeholders}}`: nothing fills them in a plugin), returned by a SessionStart hook on startup, resume and compaction as `additionalContext`, and named by a `working-rules` skill for sessions where the hook did not fire. The vault's voice and transcript notes moved out of the rules into a `voice-transcripts` skill. A test keeps the rules under 9,500 characters, the room left under Claude Code's 10,000-character cap on a hook's context. Your own `~/.claude/CLAUDE.md` is no longer replaced by a link.
- **`claude-global/settings.json` is now `settings/base.json`, without hooks, and the overlay moves to `settings.overlay.json` at the repo root** (the example is `templates/instance/settings.overlay.example.json`). `settings-build` also writes `extraKnownMarketplaces.claude-computer` (this repo) and `enabledPlugins` for `operator@operator`; an overlay can still set or unset either.
- **One root becomes two: `CC_PRODUCT` and `CC_HOME`; `CC_ROOT` is gone.** `CC_PRODUCT` is the release a tool runs from (`bin/`, `lib/`, `templates/`, `claude/`, `settings/base.json`, `packs/`), found from `lib/common.sh`'s or `lib/cc.py`'s own location with symlinks resolved (`$CC_PRODUCT` overrides it, for development). `CC_HOME` is your instance (`machines/<host>.md`, `secrets/secrets.yaml` and `.sops.yaml`, `settings.overlay.json`, `analytics.defaults.yaml`, `TASKS.md`, `DECISIONS.md`), from the env, default `~/claude-computer`. Both libs have the helpers: `cc_product_path`, `cc_home_path`, `cc_machine_file` and `cc.PRODUCT`, `cc.HOME`, `cc.product_path()`, `cc.home_path()`, `cc.machine_file()`. `secrets`, `map-check`, `security-check`, `schedule` (which also hands `CC_HOME` to its launchd jobs), `settings-build`, `analytics`, `template-pull` and the hooks read the instance from `CC_HOME` and the product from `CC_PRODUCT`; `new-app`, `new-client`, `vault-setup`, `dashboard`, `capture`, `feeds-sync`, `tasks-sync`, `vault-nightly` and `archive-pull` no longer work out a root of their own. Machine files are `machines/<host>.md`, not `docs/machines/<host>.md`. `tests/paths.sh` checks all of it, and every test now runs with a temp `CC_HOME`.
- **What an instance starts from moves to `templates/instance/`:** `machines/_example.md` (was `docs/machines/_example.md`), `secrets/README.md` and `secrets/secrets.example.yaml` (were `secrets/`), `settings.overlay.example.json` (was `settings/overlay.example.json`), `analytics.defaults.example.yaml`, and new commented stubs `instance.toml`, `packs.toml` and `brains.toml`. The template no longer has a `docs/machines/` or `secrets/` folder; the stop hook commits an instance's `machines/` and `DECISIONS.md` (it committed `docs/`). The setup, installer and update commands that use the new layout come in later changes: this one moves paths only.
- 1.0 is a clean break: there is no migration from the `claude-global/` layout beyond running `/setup` again.

## [0.9.0] — 2026-11-29

### Migrating from 0.8

1. **Pull with `template-pull v0.9.0`**, review, commit. Nothing else is required: every change below is on by default or behind a new flag.
2. **The pre-push gate is on where `core.hooksPath` is `.githooks`** (the installer and `/setup` set it; check with `git config core.hooksPath`). From now on a push runs shellcheck, ruff and the tests of the scripts it changes, so a push that used to go through can be refused; fix what it names, or `git push --no-verify` once. It needs `shellcheck`, `uv` and `jq`, all in the `Brewfile`.
3. **A second Google account is opt-in:** see `docs/SECRETS.md` before the first `--account NAME` run.

### Added

- **`.githooks/pre-push` runs CI's checks on what you push.** For the commits not yet on the remote it checks out the pushed tip into a temporary worktree and runs shellcheck and `bash -n` on changed shell scripts, ruff on changed Python, `jq` on `claude-global/settings.json`, and the `tests/<name>.sh` (and `tests/<name>-dry-run.sh`) of each changed `bin/<name>`, `install.sh`, `setup-tools.sh`, hook or test; a change under `lib/` runs every test. A failure refuses the push; docs-only pushes run nothing; `git push --no-verify` bypasses it. It is on wherever `core.hooksPath` is `.githooks`, which the installer and `/setup` already set. `tests/pre-push.sh` covers it, with its own CI step.
- **A second Google account: `--account NAME` on `gcal`, `gmail`, `gdrive` and `gtasks`** (`gcal --account work today`). The same OAuth client and scopes, with its own token in `google.token_acct_NAME`; the first run opens a browser and asks Google which account to sign in as. No flag, no change. `ACCOUNT_SCOPES` in `lib/google_auth.py` (empty by default) adds scopes to one named account only, so the others are not asked to consent again. `docs/SECRETS.md` says how to set one up; `tests/google-account.sh` covers it offline.

### Fixed

- **`secrets exec -- cmd --help` runs `cmd --help`**: `cc_wants_help` stops at `--`, so a wrapped command's own `--help` no longer prints the wrapper's help.
- **`gcal` and `gtasks` print a Google API error as one line and exit 1**, as `gmail` already did, instead of a traceback.
- **Session start no longer fails when sessions start together.** The hook fetches (once more if that fails), then rebases onto the upstream branch only when it is ahead, instead of `git pull --rebase`, which refused with "Cannot rebase onto multiple branches" when two fetches raced on `FETCH_HEAD`.
- **`tasks-sync` never treats a linked worktree as a brain**, at any depth: the plain `<repo>.wt/` folder `wt` makes was looked into, and each worktree got a vault hub.
- **`dashboard` rejects a layout that takes an item part out of the flow** (`position: absolute` or `fixed` on a badge, text, note, default, label or time), which put it on top of the item's text.
- **`dashboard` renames grid areas named with a CSS keyword** (`default`, `initial`, `inherit`, `unset`, `revert`, `revert-layer`, `auto`, `span`) to `<word>-area`, on design and on every render, so layouts saved before this heal. The browser dropped `grid-area: default` and every question's default fell into the narrow number column.
- **`dashboard init --replace` carries unanswered questions to the new page** instead of leaving them in the archive, where nothing reads them.
- **`docs-build --view` skips a file whose front matter has an impossible date** (`2026-13-45`) with a warning instead of crashing, and a plain `docs-build` in a folder with no `README.md` prints one line pointing to `--view` and exits 0 instead of failing.
- **`analytics sync` picks or creates a usable GTM workspace.** `create_version` deletes the workspace it versions, so the path kept in `analytics.yaml` went stale and the next sync failed with "Workspace is already submitted"; `setup` and `sync` now use the stored workspace only while the container still lists it, else the first listed one, else a fresh one.

## [0.8.0] — 2026-10-14

### Migrating from 0.7

1. **Take the new `template-pull` first.** A pull runs your copy's own script, and 0.7's gives up on a whole release when one file won't apply. So: `git fetch upstream '+refs/tags/v*:refs/template/v*'`, `git checkout refs/template/v0.8.0 -- bin/template-pull`, commit it, then `template-pull v0.8.0`.
2. **The daily note.** On the machine that runs it, `schedule install daily-note` again: the job's tool list now admits `commitments brief`.
3. **The vault.** Run `vault-lint`. Any `warning: unknown-property` is a typo to fix or a key you add on purpose, which goes in `~/vault/.vault-lint.yaml` (`extra_properties: {<type>: [<key>]}`). Warnings never fail the lint or the night shift.
4. **Settings.** If you worked around 0.7's CI failing on your committed `settings.overlay.json`, drop the workaround; the template's test and CI now accept it.

### Added

- **`vault-lint` warns about a property a note's type doesn't define**, naming the nearest one it does: a commitment's `dropped_on` gets "did you mean `done_on`?". A warning, not an error: it prints and appears under `warnings` in `--json`, and never changes the exit code, so the night shift's gate is unaffected. Notes with `generated:` and transcripts are exempt; keys you add on purpose go in the vault's `.vault-lint.yaml` (`extra_properties: {commitment: [priority], "*": [mood]}`). The person schema now lists `github` and `git_authors`, which `project-import` already read from the owner's note.
- `commitments brief [--days N] [--json]`: open commitments overdue and due in the next N days (default 7), and the people met yesterday from `memory/meetings/` attendees, the owner left out. `commitments list` gains `--overdue`, `--due-within N` and `--date`.

### Changed

- `/today` and the `daily-note` job add **Commitments** and **Met yesterday** to the daily note from `commitments brief`, as the vault's `CLAUDE.md` promised; `_templates/daily.md` has the two headings. The job's `--allowedTools` admits `commitments brief` (read-only); reinstall it with `schedule install daily-note`.
- `/review` flags commitments past due (and due within a week, or open with no due date for 30 days) and proposes done, dropped or a new date for each, closing through `commitments set --via review`.

### Fixed

- **`template-pull` no longer gives up on the whole release over one file.** `git apply` is all or nothing, so an instance that had taken part of a release by hand — a file the release adds already there, a file it deletes changed here — got nothing applied. Each file is now decided on its own: one you never touched takes the template's version, one you both changed merges three-way, and one that can't be merged is left as yours and listed with the command that takes the template's version. The rest of the release applies either way, and `--dry-run` reports the same lists.
- **An instance's own settings overlay no longer fails its CI.** 0.7.0's `tests/settings-build.sh` and the CI settings check asserted that `claude-global/settings.overlay.json` doesn't exist, which is true of the template and false of every instance that commits its overlay as the migration says. Now an overlay that exists must build on the base, and only the template's own repository (the one `UPSTREAM` names) refuses to ship one.

## [0.7.0] — 2026-10-14

### Migrating from 0.6

Settings first, because they change what Claude may run without asking; then the vault.

#### Your settings

`~/.claude/settings.json` stops being a link to `claude-global/settings.json` and becomes a file built from it plus your own `claude-global/settings.overlay.json`. Your own rules and preferences move from the shared file into the overlay, once, on one machine:

1. **Before pulling**, keep your current settings, edits included: `cp ~/claude-computer/claude-global/settings.json ~/settings-mine.json`.
2. `template-pull v0.7.0`. If `claude-global/settings.json` conflicts, take the template's: `git checkout --theirs -- claude-global/settings.json && git add claude-global/settings.json`. From now on that file is the template's, and you never edit it.
3. `settings-build --adopt --from ~/settings-mine.json` writes `claude-global/settings.overlay.json`: every rule you added, every template rule you took out, every preference you set. Give each removal a real `why` in place of the placeholder; move rules for one project's own commands (a deploy, a migration) into that project's `.claude/settings.json`; then `settings-build --print` and compare with `~/settings-mine.json`.
4. Commit the template's `settings.json` and your overlay together.
5. **On every machine**, after `git pull`: `settings-build --replace-link`, then `map-check --only settings`. Until then that machine runs the template's rules alone, which only ask more.

From then on, change your settings in the overlay and run `settings-build`. Something Claude Code changes in `~/.claude/settings.json` ("don't ask again", `/config`, `/model`) shows up in `map-check`; `settings-build --adopt` keeps it, `--force` drops it.

#### An existing vault

The vault's layout changes: `people/` and `projects/` at the root move into `memory/`, beside the new entity folders. Once, on the vault's home machine, with Obsidian closed and the vault committed:

1. **The new files.** Copy `templates/vault/CLAUDE.md` over `~/vault/CLAUDE.md` (carry across any rules of your own), add `Home.md` and the `memory/` folders, and replace `_templates/` with the template's (`transcript-summary.md` is retired: a transcript now becomes a meeting note).
2. **People.** `git mv people/* memory/people/`, then rewrite the links: `rg -l '\[\[people/' ~/vault | xargs sed -i '' 's/\[\[people\//[[memory\/people\//g'`.
3. **Projects.** Hubs now live in `memory/projects/`, which `tasks-sync` writes. Move any hub with text of your own there (`git mv projects/<name>.md memory/projects/`, then add `type: project`, `status`, `repo` and `local`), rewrite `[[projects/` links the same way, and delete the rest of `projects/`: those were generated copies. Then `rmdir people projects`.
4. **Yourself.** `memory/people/<your git user.name as a slug>.md` with `type: person`, `created`, `name` and `me: true`; add `github:` and `git_authors:` lists if you have committed under other accounts or names, so `project-import` counts those commits as yours.
5. **Check.** `vault-lint` and fix what it reports; `tasks-sync`; commit the vault.
6. **Projects you no longer have checked out** (optional): `project-import --catalogue --vault ~/vault` lists every repo of yours with a proposed tier; the night shift then writes hubs for the `hub` tier, a few a night.
7. **The night shift** (optional): `schedule install vault-nightly` on the vault's home machine, and `schedule install daily-note` again so the morning draft keeps `## Overnight`. Try it first on a copy: `vault-nightly --vault <a clone> --no-route --quiet`.

### Added

- **The vault's memory graph.** Two layers: `notes/` and `daily/` are yours; `memory/` is Claude's graph of people, orgs, meetings, decisions, commitments, topics and projects, built only from evidence in `sources/`, every fact a cited log line. The schema is the vault's `CLAUDE.md` (Properties, Rules, Jobs, Projects); `Home.md` has live views of open commitments, recent meetings and people; new `_templates/` for each type. `/transcripts` turns a recording into a meeting note with its people, decisions and commitments; `/inbox` files your own thinking into `notes/` and material from elsewhere into `sources/`.
- **`bin/vault-lint`** checks notes against that schema — required properties, dates, enums, wikilinks that resolve, cited log lines, duplicate people and orgs, a person's dated `ties`, each script block's markers whole — and must pass before anything lands.
- **`bin/project-import`** snapshots a GitHub repo into `sources/repos/<repo>.md` through `gh api` (metadata, languages, commits, file tree, README, CLAUDE.md, DECISIONS.md; no clone), and `--catalogue` lists every repo with a proposed tier — hub, catalogue row or skip — by your own commits. Project hubs are keyed by repo and outlive the checkout.
- **`bin/commitments`** lists open commitments, yours first, and closes or reopens one with your word as the evidence (a dated `sources/confirmations/` note).
- **`bin/vault-nightly`**, the night shift (`schedule install vault-nightly`, 04:30): `claude -p '/inbox nightly'` files transcripts and captures and writes a few project hubs, in a git worktree of the vault, with `--permission-mode dontAsk` and a short tool list; it lands only past a gate (`vault-lint` clean, nothing deleted outside `inbox/`, nothing uncommitted), routes tasks to other brains through a file it validates, and reports under `## Overnight` in the next daily note. A failed run leaves the vault untouched and says so.
- **`bin/settings-build`** builds `~/.claude/settings.json` from the template's `claude-global/settings.json` and the instance's `settings.overlay.json` (rules to add, rules to remove with a reason, keys to set or unset; `claude-global/settings.overlay.example.json` shows the shape). It won't remove a deny rule or an ask rule that guards secrets. `--check` tells an edit made in `~/.claude/settings.json` from a build that is out of date; `--adopt` folds those edits into the overlay; `--adopt --from <file>` turns a whole settings file into one. `map-check` gains a `settings` check, and `tests/settings-build.sh` runs in CI.
- `tests/vault-lint.sh`, `tests/project-import.sh`, `tests/tasks-sync.sh`, `tests/vault-nightly.sh` and `tests/commitments.sh` run offline in CI (fixtures, recorded GitHub responses, a stand-in `claude`).

### Changed

- **`tasks-sync` writes hubs in `memory/projects/`** (a hub for every brain with a GitHub remote, created if missing), and `maps/tasks.md` shows only what needs eyes: Unassigned, overdue, Now, and one line per brain. A hub whose checkout has gone gets its Tasks block frozen and is listed under "Hubs to close" for `/review`; a damaged block heals on the next run.
- `/setup` builds `~/.claude/settings.json` with `settings-build` instead of linking it, and folds a settings file you already have into your overlay.
- **`rclone` asks only for what writes.** `Bash(rclone:*)` on the ask list becomes one ask per verb that writes, configures or serves (copy, sync, bisync, move, delete, purge, mkdir, config, serve, mount, rc, link, backend, selfupdate, authorize and the rest), plus `Bash(rclone -*)` for a flag before the verb, which the per-verb rules can't see. Listings (`lsf`, `lsjson`, `lsl`, `size`, `check`) are allowed, as are `vault-lint`, `gmail search`, `gmail get`, `shellcheck`, `launchctl list` and `defaults read`. `rclone.conf` stays denied to `Read`.
- `/archive` and `/graduate` close or update the project's hub (a fresh snapshot, `status`, `ended`, the Tasks block frozen); `/today` keeps the night shift's `## Overnight`; `schedule`'s daily note keeps it too.

### Fixed

- **Turning the rm-guard hook off.** The docs said `CC_RM_GUARD=off` in `~/.claude/settings.local.json`; Claude Code reads `settings.local.json` only inside a project's `.claude/`, so that never worked. Set it as `env` in the settings overlay (every machine) or export it in `~/.zshrc.local` (one machine, sessions started from a terminal).
- **`vault-setup` restores what a fresh clone of the vault is missing, and never deletes a plugin's settings.** The vault commits each plugin's `manifest.json` and `data.json` but ignores its code, so on a second machine every plugin looked "already installed" with no `main.js` and Obsidian loaded nothing. A plugin now counts as installed only when its code is there. Every id in `.obsidian/community-plugins.json` with a committed manifest — not just obsidian-git, dataview and templater — gets the code for that manifest's version (the release tagged `<v>` or `v<v>`, else the latest, said so), and the committed manifest is kept. The theme named in `appearance.json` is fetched from Obsidian's theme registry when its `theme.css` is missing. Files are moved into the plugin's folder one by one, so `--upgrade` no longer deletes `data.json`, as it did. `tests/vault-setup.sh` covers the fresh clone, the theme and settings across `--upgrade`.

## [0.6.0] — 2026-10-13

### Migrating from 0.5

On each machine, after pulling this release:

1. **Pull it.** `template-pull` arrives with this release, so bring the script in first, commit it, then let it apply the rest (needs the `upstream` remote; `/setup` adds it):
   ```bash
   git fetch --no-tags upstream '+refs/tags/v*:refs/template/v*'
   git show refs/template/v0.6.0:bin/template-pull > bin/template-pull && chmod +x bin/template-pull
   git add bin/template-pull && git commit -m "template-pull from v0.6.0"
   bin/template-pull v0.6.0 --from v0.5.0
   ```
   Resolve any conflicts, review `git diff --cached`, commit and push. It writes `.template-version`, so later releases are just `template-pull <tag>`.
2. **Google.** In your Google Cloud project, enable the APIs for the scopes you will use (Tasks, Docs, Sheets, Slides, People, Chat, Meet, Analytics Data and Admin, Tag Manager), and publish the OAuth app to production if it is still in Testing ([`docs/SECRETS.md`](docs/SECRETS.md)). The new scopes (`tasks`, `calendar.calendarlist.readonly` and the wider set) mean the next `gcal`, `gmail`, `gdrive` or `gtasks` run opens the browser for consent once.
3. **Packages.** `brew bundle` (and `brew bundle --file Brewfile.dev` on dev machines): `naabu` arrives and `typescript-language-server` for the TypeScript plugin; `brew uninstall nmap` if nothing else of yours uses it.
4. **Scheduled jobs.** A plist written by `schedule` under bash 5.2 or newer has a mangled command (`<lt;`), so reinstall each job you run: `schedule list`, then `schedule install <job>` for each one loaded.
5. **Capture** (optional, one machine only): set `telegram.chat_id` if `tg-send` doesn't already use it, then `schedule install capture` there.
6. **Shell and terminal.** `dotfiles/zshrc`, `dotfiles/ghostty.config` and `dotfiles/gitignore_global` are linked, so they change on pull: open a new terminal window, and restart Ghostty for the tab titles. Restart Claude Code so it loads the new `settings.json` (the `rm` rule, the LSP plugins, `dashboard` and `docs-build` allowed).
7. **Projects** made before this release keep working as they are. A web app moves to Workers through OpenNext by copying `templates/web/wrangler.jsonc` and `open-next.config.ts` and adding the scripts `new-app web` now adds; an `.envrc` can move to one `ENV_VAR=<name>.<field>` pair per key, as the templates now do.

### Added

- **`bin/template-pull`: bring a template release into your instance.** A copy made with "Use this template" shares no history with the template, so `git merge` refuses. `template-pull` lists the releases, and `template-pull <tag>` applies the template's diff from the release you are on to that one, three-way (`git diff --binary | git apply --3way --index`): your changes survive, only lines both sides changed conflict, and a file you deleted stays deleted (named, if the template changed it). Nothing is committed; it ends with the CHANGELOG for those releases. `--dry-run` tries it in a throwaway worktree. The release you are on is in the new `.template-version`. **Existing instances:** you have no `.template-version` yet, so the first time pass `--from <the release you were made from>` (an earlier one is safe: what you already have applies as a no-op); the file is written then. `tests/template-pull.sh` runs in CI. Releasing is written down in `CONTRIBUTING.md`.
- **`bin/capture`: your phone and your email into the vault inbox.** Messages you send your Telegram bot become notes in `~/vault/inbox/` (text as sent; photos and documents saved alongside; voice notes transcribed on the Mac by `macparakeet-cli`, nothing leaves it), and so does every Gmail message you label `vault`, which is then relabelled `vault/filed`. Only `telegram.chat_id`'s messages are kept; each run commits the vault and replies "📥 n saved". `schedule install capture` runs it every 5 minutes, on one machine only: Telegram gives each message to whichever machine asks first. `/setup` offers it; `tests/capture.sh` runs it offline in CI.
- **`gcal day DATE` and `gcal at START --minutes N`.** `at` lists the timed events overlapping a span, most overlap first (`_overlap_min` in `--json`); `/transcripts` uses it to name a recorded meeting and its attendees.
- **`gmail draft|send --attach FILE`** (repeatable, 25 MB in all). Messages go up as a media upload, which the API needs above about 5 MB.
- **Google Tasks: `bin/gtasks`** (`lists`, `list`, `handoff`, `done`). Google Tasks becomes the high-level list you jot into from anywhere: `/review` proposes a brain for every task not handed over yet, writes it into that brain's `TASKS.md` tagged `#gtasks`, and `gtasks handoff` notes `→ <brain>` on the Google task, which stays open until the brain's work is done. **Existing instances:** enable the Tasks API in your Google Cloud project; `lib/google_auth.py` asks for the new `tasks` scope, so the next `gcal`, `gmail`, `gdrive` or `gtasks` run opens the browser for consent once.
- **The tab title names the client, project or product.** `dotfiles/zshrc` titles each tab from where the shell is: `~/clients/<name>`, `~/projects/<name>` and `~/products/<name>` give `<name>`, a `wt` worktree gives `<name> ⎇ <branch>`, anywhere else under `~` its top folder; over ssh the host comes first. `tabtitle <text>` pins a title, `tabtitle` alone goes back to automatic. Ghostty's own title and oh-my-zsh's are off; Claude Code still sets the title while it runs, so `/rename` reaches the tab.
- **`dotfiles/ghostty.config` loads `~/.config/ghostty/local.ghostty` last**, when present: per-machine overrides that are never committed.
- **`bin/https-check`: every public domain redirects http to https.** It fails a domain whose `http://` doesn't answer 301/308 to `https://`, and `--fix` turns on Cloudflare "Always Use HTTPS" for th [... omitted end of long line]
- **`gmail attachments <id>`** lists a message's attachments, and `--save DIR` writes them there — by file name only, never a path from the sender, and never over an existing file.
- **`secrets unset <name.field>`** removes one value, and its name once no field is left. It asks on a terminal and needs `--yes` without one; exit 5 if the value isn't set. Renaming a secret no longer needs a raw `sops unset`.
- **Progress dashboards for long tasks.** `bin/dashboard` keeps a live page at `.dashboard/index.html` in the project: tasks (pending, in progress, done, blocked, cancelled), questions waiting for you with each proposed default and whether it was applied, the latest deliverables with links, current blockers, the last real update and a separate live clock. One self-contained file — it opens with a double-click, works offline and reloads every 10 seconds; `dashboard snapshot` makes a copy labelled as one, for attaching. Subcommands: `style` (light, dark or auto, which follows the system), `init`, `task`, `question`, `deliverable`, `blocker`, `remove`, `open`, `render`, `redesign`, `snapshot`, `show`, `path`. It writes only to `.dashboard/` and `~/.config/claude-dashboard/style.json`.
- **`gcal` covers every calendar.** `gcal calendars` lists them; `gcal list` (now across all calendars shown in Google Calendar, labelled), `gcal today` and `gcal search "query"` (a year back and ahead); `--calendar` takes a name or an id. One new read-only scope, `calendar.calendarlist.readonly`; the next run asks for consent again.
- **A dashboard designer** (`claude-global/agents/dashboard-designer.md`, Sonnet at medium effort) designs the layout once per task. `bin/dashboard` runs it headless with no tools, no MCP, no settings or hooks, no CLAUDE.md or memory, from an empty folder; it sees only the task's facts, the saved style and design guidance (the `frontend-design` skill's, if installed). Its CSS and HTML are validated before use — no scripts, no outside resources, only known markup, every data slot exactly once — and a rejected or failed design keeps the last good page and says exactly what failed. `lib/dashboard/page.html` is the trusted skeleton: the clock script, a Content-Security-Policy that allows only that script by hash, and the 10-second reload. `tests/dashboard.sh` (in CI, with a stub designer) covers validation, unchanged timestamps, the last good page on failure, the designer's flags and folder, and that writes stay inside `.dashboard/`.
- **Three rules in `claude-global/CLAUDE.md`:** long tasks (more than five steps or over 30 minutes) get a dashboard first, opened and checked, and updated after every step; questions go on the dashboard with a proposed default while work continues, and a default is applied only when safe, reversible and within Claude's authority — never for publishing, spending, deleting, credentials, strategy or policy; a status question is not a stop.
- **Code intelligence for Python and TypeScript.** `claude-global/settings.json` enables the official `pyright-lsp` and `typescript-lsp` plugins, so Claude navigates by symbol (definitions, references) instead of by grep, and sees type errors after each edit. Their servers come from `Brewfile.dev`: `pyright` (already there) and the new `typescript-language-server`. On a machine without the dev layer, the plugins load but find no server.
- **A documentation standard, and `bin/docs-build` to keep it.** Project docs are Markdown with YAML front matter in `docs/` (`README.md` as the index, `NN-name.md` per topic, an `AGENTS.md` of conventions). `docs-build` validates them (front matter, `depends_on`/`related`, every link and `#anchor`, stale `<!-- include: -->` blocks) and generates `llms.txt`, `data/manifest.json`, `data/glossary.json` and `index.html`: every document in one offline page with search, contents, dark mode and print styles (`lib/docs/page.html`, `lib/docs/style.css`). A project adds its own checks, data files and sidebar text in `docs/docs_ext.py`. `--check` validates only; `--init` starts `docs/` from `templates/docs/`; `--vendor` writes a self-contained `docs/build.py` for repos built without the template; `--view` renders any Markdown tree, front matter or not, into the same page for reading. `docs/DEV-GUIDELINES.md` gains a "Documentation" section; `claude-global/CLAUDE.md` gains the rule. `tests/docs-build.sh` runs in CI.
- `new-app` starts `docs/` in every new project and each template's `just lint` runs `docs-build --check docs`; `new-client` starts `docs/` with a vendored `build.py`. Both skip the step, and say how to run it later, when uv or pandoc is missing.
- The session-start hook rebuilds a reading copy of the brain's own Markdown at `~/claude-computer/.docs-view/index.html` in the background. `.docs-view/` is in `dotfiles/gitignore_global`; `docs-build` is allowed in `settings.json`.
- **GA4 and Tag Manager from a file.** `bin/analytics` reads a project's `analytics.yaml` and applies it: `setup` creates (or finds by name) the GA4 property, web data stream and GTM container with the Google tag; `sync` creates custom dimensions, key events and one data-layer variable, trigger and GA4 event tag per event, and saves a container version; `publish` makes it live and is never run automatically; `funnel` and `report` run the funnels and reports named in the file against GA's Data API; `snippet`, `accounts` and `init` round it out. `--dry-run` prints the plan. `tests/analytics.sh` (in CI) is offline. `templates/web/analytics.yaml` starts it for web projects, `analytics.defaults.example.yaml` shows the optional account defaults (copy it to `analytics.defaults.yaml`), and `docs/DEV-GUIDELINES.md` gains an "Analytics" section and a "Marketing analytics, tags" row beside the relabelled "Product analytics" row.
- **`gmail draft`, `send` and `label`.** `bin/gmail` can now create drafts, send mail and manage labels, not only search and read. `claude-global/CLAUDE.md` says to ask before every `send`.
- **`## Brew skipped` and `<process>:*` in machine files.** Bullets under `## Brew skipped` are Brewfile entries deliberately not installed on that machine, so `map-check` no longer reports them missing; a port bullet `<process>:*` accepts any port that process listens on (macOS's `rapportd` picks new ones every boot). `docs/machines/_example.md` shows both.
- **`google_tag:` in `analytics.yaml`.** `analytics sync` sets the Google tag's fields from data-layer variables — for example `page_location`, so a site whose URLs carry personal data in the query string sends only the path. `analytics report` takes `event:` to count one event, and repeated column headers from the Data API are merged.
- **Web apps deploy to Workers through OpenNext.** `templates/web` gains `wrangler.jsonc` and `open-next.config.ts`; `new-app web` adds `@opennextjs/cloudflare` and `wrangler` with `preview`, `deploy` and `cf-typegen` scripts, and `just deploy` is `pnpm run deploy`. Plain `wrangler deploy` cannot run a Next.js app on Workers.

### Changed

- **`/new-app` and `/new-client` set up, then stop.** The session that runs them builds the skeleton and the brain; plans, research, drafts and code go into the new project's `## Now`, for a session started in it.
- `dotfiles/gitignore_global` ignores `.claude/settings.local.json` in every repo: per-project permissions are one machine's, never shared.
- **`naabu` replaces `nmap` in the Brewfile.** Open-port scanning is the job it does; naabu is one binary with no dependencies, where nmap brought Lua, liblinear and `ndiff` on Homebrew's Python for scripts, service and OS detection the template doesn't use. `nc -z host port` covers a single check.
- Every template's `.envrc` loads each key on its own (`ENV_VAR=<name>.<field>` pairs through `secrets env --only`): a key not stored yet is reported and skipped, and the rest still load.
- `docs/DEV-GUIDELINES.md`: every public site gets a cookie banner with Consent Mode denied until Allow; before Allow GA still receives cookieless pings, so a privacy page must not say nothing is sent; PostHog is gated by the same banner or runs cookieless. No secret in any `.env` file.
- `new-app web` pins `@playwright/test` exactly to `setup-tools.sh`'s `PLAYWRIGHT_VERSION`, so a new project reuses the Chromium build already in the machine's cache instead of downloading another (~200 MB).
- Every template's `.envrc` loads keys from the sops store (`secrets env --only`), not Bitwarden; `.env.local` is for local, non-secret values only.
- `docs/DEV-GUIDELINES.md`: Next.js deploys through OpenNext; Turso is allowed on Workers when each product needs its own database; CI checks every push and deploys are by hand where there are migrations (deploy-on-tag only for real releases); new rows for a health check and for reading secrets only where they're used; PostHog may be one shared project for a portfolio of small products; the `.env.local` rule; Playwright pinned exactly to the fleet's version, sharing one browser cache; a file another tool reads by path keeps its name and format.
- `tasks-sync` skips linked git worktrees: a worktree is a branch of a brain, not a second brain.
- `/upstream` never carries a section headed "This instance (not for upstream)", so an instance can keep its own notes in a shared document.
- `dotfiles/gitignore_global` ignores `.dashboard/`. `claude-global/settings.json` allows `dashboard`.
- **`rm` in temporary folders no longer prompts.** A PreToolUse hook, `claude-global/hooks/rm-guard.py`, replaces the `Bash(rm:*)` ask rule. It allows a plain `rm` whose targets are all literal absolute paths strictly inside `/tmp` or `$TMPDIR` (after resolving symlinks, with no `..`), and returns "ask" for every other `rm`: compound commands, variables, globs, `~`, `sudo`, `xargs`, relative paths, and the temporary folder itself. It fails closed. `tests/rm-guard.sh` runs in CI.
- **Wider Google scopes.** `lib/google_auth.py` asks for Gmail modify, Calendar events, Drive, Docs, Sheets, Slides, Contacts, Chat, Meet, Analytics (read and edit) and Tag Manager (read, edit containers, versions, publish). When the stored token lacks a scope, the next run asks for consent again instead of failing with 403s. `docs/SECRETS.md`: publish the OAuth app to production (External consent screen, Branding filled in, no logo) — in Testing, Google expires the sign-in every 7 days.
- **The rm-guard hook is no longer wired into `claude-global/settings.json`.** It still ships, with its test in CI, as an optional PreToolUse hook; `CC_RM_GUARD=off` in a machine's environment turns it off there. See `docs/TEMPLATE-DECISIONS.md` for how to wire it in.

### Fixed

- **`gmail` reports a Google API error in one line** (`Google API 400: Invalid ids value`, exit 1) instead of a traceback.
- **The Google wrappers no longer hang where IPv6 resolves but has no route.** httplib2 connects to the first address it gets and waits for the timeout; `lib/google_auth.py` now orders IPv4 addresses first, and IPv6 is still tried after them.
- **`setup-tools.sh autoupdate` works on a freshly erased Mac**: it creates `~/Library/LaunchAgents`, which `brew autoupdate start` needs and won't create.
- **`install.sh`'s last step works in the window it ran in.** When that shell started without Homebrew on its PATH, `claude` isn't found there until the profile loads, so step 1 now says to open a new window or run `exec zsh -l` first.
- **The Stop hook pushes `docs/` again in an instance with an `upstream` remote.** It asked a bare `gh repo view` whether the repo was public, and gh answers for the `upstream` remote when one exists — the public template — so every `docs/` change was committed but never pushed. It now names `origin` by URL; `/setup`'s privacy check does the same.
- **`rm` asks again.** Unwiring the rm-guard hook left `rm` with no rule at all, since the hook had replaced the `Bash(rm:*)` ask rule. The rule is back in `claude-global/settings.json`, so every `rm` prompts, as the README and `docs/TEMPLATE-DECISIONS.md` say; opting into the hook means removing it.
- **`dotfiles/zshenv` exports `SOPS_AGE_KEY_FILE`**, so a plain `sops` in a terminal finds the age key; macOS's default would be `~/Library/Application Support/sops/`.
- **A slow GitHub API no longer hangs `secrets`.** The visibility check before a push (`gh repo view`) gives up after 15 seconds (`cc_timeout`: `timeout`, `gtimeout` or perl's alarm), and the change is committed locally, not pushed, with a message saying so.
- **Dashboard layouts can no longer stack the status badge on the time.** The designer's guidance lists each item's parts in order, and a `+` selector joining two parts that are never neighbours (`.dash-badge + .dash-time`) is rejected before use.
- `analytics` validates custom dimension names before calling Google (letters, digits, underscores and spaces); the starter `analytics.yaml` from `init` used "Sign-up method", which GA rejected with a 400.
- **No more startup warning about `Write(~/.config/sops/**)`.** Claude Code matches only `Edit(path)` rules for file writes, so the `Write(...)` deny rule never matched anything and was reported at every start. It is removed; `Edit(~/.config/sops/**)` was already in the deny list, so no protection is lost.
- **`rm-guard` no longer asks about every chained command that contains `rm`.** Each simple command in a chain is checked; relative paths count after a literal `cd` into a temporary folder; a chain whose every `rm` is safe gets no decision from the hook, so the rest of the chain still goes through the normal permission checks (the hook never allows a whole chain). Heredocs, `$( )`, redirections, `sudo` and `xargs` still ask.
- **`transcripts-sync` exports every MacParakeet transcript once.** MacParakeet stores ids as 16-byte UUID blobs; the script wrote Python's `b'...'` representation into notes and crashed saving its cursor after the first note, so one transcript was re-exported every run and the rest never were. Ids are now UUID text, the cursor compares by hex, notes written with the old `b'...'` ids are still recognised, and a crash prints one line instead of a traceback.
- **`schedule` escapes the command in the plist correctly on bash 5.2+.** `${cmd//</&lt;}` treats `&` in the replacement as "the matched text" since bash 5.2, turning `<` into `<lt;`; the escaping now uses `sed`, which behaves the same on bash 3.2 and 5.

## [0.5.0] — 2026-10-04

Bitwarden leaves; machine secrets move into one sops + age file in your private instance, read by the wrappers and never by Claude. A plaintext dotenv file moves in with one command, and projects get their secrets through `secrets exec`. And the terminal changes: every Ghostty window opens into one herdr session that tracks each agent — working, blocked, done or idle — under a powerlevel10k-style prompt.

### Removed

- **Bitwarden.** `bitwarden-cli` and the `bitwarden` cask leave the `Brewfile`; `bin/secrets-unlock`, the `unlock` alias in `dotfiles/zshrc`, the `bw` and `secrets-unlock` permission rules and the `bw-session*` ignore go with them. Machine secrets are in the sops store (`bin/secrets`); human logins belong in whatever password manager you use, which the template no longer installs. `age` and `sops` move from "Optional" to "Needed by the setup itself". An upgraded machine keeps Bitwarden installed until you `brew uninstall bitwarden-cli` (and the cask, if you want); `map-check` reports them as unrecorded until then.

### Added

- **`bin/secrets` and a sops + age secret store.** `secrets/secrets.yaml` in the private instance holds every machine secret as `<name>.<field>`, encrypted to each manager's age key and a paper backup key; `secrets/secrets.example.yaml` is its shape and `secrets/README.md` the rules. Subcommands: `status` and `check` (no decryption), `init [--first]`, `set` (hidden prompt, stdin or `--from-file`), `import-env` (a dotenv file in one pass — names and counts only, `--dry-run`, `--map`), `recipients` (generates `.sops.yaml` from each machine file's `age_recipient:`), `admit`, `revoke` (re-encrypts, rotates the data key, lists what to rotate at providers), `backup-key` and `backup-verify` (terminal only), `env` and `exec --only NAME,… -- <cmd>` (secrets as environment variables for one command). `push` for headless boxes is designed, not built. `lib/common.sh` gains `cc_sops_get`/`cc_sops_set` and friends. `tests/secrets.sh` runs it end to end on throwaway keys in a hermetic HOME — two machines, admit, revoke, import-env, exec, the paper key through a pty, argv logging, gitleaks — and CI installs age, sops 3.11.0 (the floor) and gitleaks to run it. `.gitignore` ships only the store's README and example.

- `security-check` gains three checks: `age-key` (mode 600 in a 700 directory, outside any git work tree, one key only — the paper backup key on disk fails — and no age private key committed in the instance), `secrets-encrypted` (every non-empty value in `secrets/secrets.yaml` and `secrets/hosts/*.yaml` is `ENC[…]`; names the offending paths, never a value) and `instance-remote` (the instance's own origin is not public; the template is exempt). `map-check` gains `secrets`: this machine's key matches its `age_recipient:`, `.sops.yaml` matches the machine files and `backup.pub`, and the store is encrypted to exactly those recipients, so a pending `admit` or `revoke` shows as drift. Neither decrypts anything. Both are covered in `tests/secrets.sh`.

- **Permission rules for the store** in `claude-global/settings.json`, asserted in CI: Claude is allowed `secrets status`, `secrets check`, `secrets recipients --check` and `sops filestatus`; asked before `secrets init`, `set`, `import-env`, `recipients`, `admit`, `revoke`, `push` and `exec`, and before `sops updatekeys`/`rotate`; denied every `sops` command that prints or edits values (`decrypt`, `-d`, `edit`, `exec-env`, `exec-file`, `set`, `unset`, `publish`, `keyservice`, a bare `sops secrets/…`), `age -d`, `age-keygen`, `secrets env`, `secrets backup-key`, `secrets backup-verify`, `secrets set … --stdin`, and reading or writing `~/.config/sops/`. `secrets set` now takes a typed value only at a terminal prompt; a program pipes one with `--stdin` (as `lib/cc.py` does), which Claude is denied.

- **Hooks know about the store.** The SessionStart hook reports `secrets status` in a line (or the lines that need a human), instead of Bitwarden's lock state. The Stop hook commits `secrets/` and `.sops.yaml` along with `docs/`, but only when every value in the store is encrypted; otherwise it commits `docs/` alone and says why, naming paths, never values. The pre-commit hook refuses a staged sops file with a plaintext value, anything under `secrets/` that isn't sops-encrypted (a store decrypted in place), and — in the template — the store, `.sops.yaml`, `backup.pub` or a filled-in `secrets.example.yaml`. All three are driven in `tests/secrets.sh`.
- **herdr in every terminal.** `brew "herdr"` in the base `Brewfile` and a new `dotfiles/herdr.toml` (linked to `~/.config/herdr/config.toml`). Ghostty runs `herdr` in every window, so all windows and the ⌥Space quick terminal share one persistent session; its sidebar shows each agent as working, blocked, done or idle, and macOS notifies you when one finishes or needs you. Ghostty's ⌘ shortcuts drive herdr instead of Ghostty's own tabs and splits: ⌘T tab, ⌘W pane, ⇧⌘W tab close, ⌘D / ⇧⌘D split, ⌘1–9, ⌘[ ⌘], ⌘⌥ arrows, ⇧⌘↩ zoom, ⌘B sidebar, ⌘J jump to the agent that needs you, ⌘O workspaces, ⇧⌘N new workspace, ⌘K clear pane; ⌥1–9 focuses an agent. `/setup` phase 6 has the two permission steps (Notifications, Accessibility).

### Changed

- **Every wrapper reads its key from the sops store**, not Bitwarden: `cc_secret <name> <field>` in bash (`cc_secret tavily api_key`) and `cc.secret(name, field)` in Python both decrypt one value with `sops decrypt --extract`, after checking by name — without decrypting — that it is set and encrypted. The new paths: `telegram.token`/`chat_id`, `tavily`/`firecrawl`/`jina`/`exa.api_key`, `r2.access_key_id`/`secret_access_key`/`endpoint`/`bucket`, `r2-crypt.password`/`salt`, `google.credentials`/`token`. Exit code 4 now means "no age key, or this machine isn't a recipient". The Bitwarden session helpers leave `lib/common.sh` and `lib/cc.py`; `tests/library-push.sh` stubs `sops` in place of `bw`.
- **The prompt** (`dotfiles/starship.toml`) is a powerlevel10k-"rainbow" look-alike: a two-line frame, rounded coloured segments, and exit status, duration, Node/Python version and the clock on the right of line 1. It is sized for a herdr pane beside the sidebar; the path shows at most two folders, and the host only over SSH.
- **Ghostty** (`dotfiles/ghostty.config`): Solarized Dark, MesloLGS Nerd Font Mono 14 (the `font-meslo-lg-nerd-font` cask replaces `font-jetbrains-mono-nerd-font`), tabs in the title bar, new tabs and splits in the current folder, SSH-friendly shell integration (`ssh-env`, `ssh-terminfo`), a quick terminal on ⌥Space, and no window restore (herdr keeps the session).

- **darktable is an optional manual install**, no longer in `Brewfile.dev`. Homebrew disabled its cask on 2026-09-01 because darktable's macOS build fails Gatekeeper, so `brew bundle --file Brewfile.dev` failed on that line on every machine. Only the camera brain uses it, so `/setup` phase 6 now asks, and on a yes it is a human step: download from darktable.org, then **Open Anyway** under Privacy & Security. The camera brain's `CLAUDE.md` says to flag a missing `darktable-cli`.

- **`/setup` phase 5 is Secrets**: install age and sops, `secrets init --first` on the fleet's first machine (the human then makes and verifies the paper backup key) or `secrets init` plus `secrets admit <host>` on a manager for any later one, then the human sets values (or Claude dry-runs `import-env` for a dotenv file and asks before importing). Phase 0 also removes the secrets-store block from `.gitignore` when an instance is created. `/rotate` updates a value with `secrets set` and finds consumers by `<name>.<field>`; `/new-app` puts an app's PostHog key at `posthog.<name>`, read through `secrets env`/`secrets exec`; `/upstream`'s hygiene step checks that no store, `.sops.yaml` or age key travels to the template.

- **Docs describe sops + age everywhere.** `docs/SECRETS.md` is rewritten: the store, the table of `<name>.<field>` secrets, setting values, `secrets exec` for projects, the rules for Claude, removing a machine, **Migrating from a plaintext dotenv file** and **Migrating from Bitwarden**. The README's Trust section, `CLAUDE.md`, the global `CLAUDE.md`, `SECURITY.md`, `CONTRIBUTING.md`, `DEV-GUIDELINES.md`, `FIRST-PROMPT.md` and the `web`/`cli`/`desktop`/`mobile`/`client`/`archive` templates follow; `secrets/README.md` gains client secrets (a sops file in each client repo). The example machine file gains `age_recipient:` in its frontmatter and the age key under Sensitive locations. `docs/TEMPLATE-DECISIONS.md` supersedes the Bitwarden entries.

- The README diagrams show the secrets store instead of Bitwarden: the map's bottom card, the build's Phase 0 and Foundation steps (a passwords app for your own logins; the age key and admission), the session loop's `secrets status`, the `bin/` chips and the hero's list. `docs/diagrams/render.py` changed and every SVG was regenerated from it.

### Fixed

- **The Google OAuth token no longer passes through a command line.** `lib/cc.py`'s `set_note()` handed the base64-encoded token, refresh token included, to `bw create`/`bw edit` as an argument, readable by any process through `ps` — against the repo's own rule. The token now goes to `secrets set` on stdin.
- **The Google token is refreshed in memory and written back only when Google issues a new refresh token** (or after the first consent), through `secrets set`, which commits. Writing it after every hourly refresh would have committed the store once an hour on every machine, each commit conflicting with the others. `tests/secrets.sh` checks both paths with fake google-auth modules.
- `dotfiles/ghostty.config` named the themes `Builtin Solarized Light` and `Builtin Solarized Dark`, which Ghostty 1.3 doesn't have (`ghostty +validate-config` reports them), so Ghostty fell back to its default colours. It now uses `iTerm2 Solarized Dark`.
- `Brewfile.dev` installs `cloudflare-wrangler`, Homebrew's name for Wrangler. It listed `brew "wrangler"`, which is not a formula, so `brew bundle --file Brewfile.dev` failed on that line. The command is still `wrangler`.

### Migrating from 0.4

Doc-only: nothing moves your Bitwarden items for you. On each machine, after `/upstream` brings 0.5.0 into your instance:

1. **`.gitignore`.** Delete the secrets-store block (`# The secrets store` … `# end of the secrets-store block`) and any bare `secrets/` line left from 0.4, so `secrets/secrets.yaml`, `secrets/backup.pub` and `.sops.yaml` can be committed. Your instance must be private: `security-check` now fails `instance-remote` if it isn't.
2. **Tools.** `brew install age sops` (sops 3.11 or newer) — `brew bundle` does it.
3. **Keys.** On one manager, `secrets init --first`; then, in a terminal, `secrets backup-key` (write the paper key down twice, keep the sheets apart) and `secrets backup-verify`. On every other manager, `secrets init`, then `git pull && secrets admit <host>` on the first, then `git pull`.
4. **Values.** For each Bitwarden item, `secrets set <name>.<field>` in a terminal; the mapping is in [`docs/SECRETS.md`](docs/SECRETS.md#migrating-from-bitwarden-04--05). Keys in a plaintext dotenv file go in with `secrets import-env <file> --dry-run`, then without `--dry-run`. Don't copy `google-token`: the next `gcal` asks for consent and stores a fresh one. `secrets check` shows what's left.
5. **Shell and projects.** Drop any `unlock` alias or `BW_SESSION` export from your own dotfiles, replace `source <dotenv>` with `secrets exec --only NAME,… -- <cmd>`, and in apps' `.envrc` replace `bw get` with `secrets env --only …`.
6. **Clean up.** `brew uninstall bitwarden-cli` (and the `bitwarden` cask if you don't use the app); delete the old Keychain item with `security delete-generic-password -s claude-computer-bw-session`; record `age_recipient`, the key under **Keys** and `~/.config/sops/age/` under **Sensitive locations** in your machine file (`secrets init` writes the first); `map-check` should then be clean.
7. **Terminal.** `brew bundle` installs `herdr` and the `font-meslo-lg-nerd-font` cask (the JetBrains Mono cask can go). Link `dotfiles/herdr.toml` to `~/.config/herdr/config.toml`; `dotfiles/ghostty.config` and `dotfiles/starship.toml` are already linked, so they change on pull. Quit Ghostty (⌘Q) and reopen it, then allow Notifications and, on the first ⌥Space, Accessibility. If you kept your own Ghostty or Starship config, compare it with the new ones first.

## [0.4.0] — 2026-10-03

Clients get their own repos, Claude gets one search tool and quieter output, and Syncthing leaves.

### Removed

- **Syncthing**: from the `Brewfile` (formula and app), the README's sync table and the example machine file. Two-way sync of a folder of git repos can corrupt them, and a deletion on one machine deletes everywhere; git and R2 already give every folder one way off the machine. An existing machine keeps it installed until you `brew uninstall syncthing` and `brew uninstall --cask syncthing-app`; `map-check` reports it as unrecorded until then.

### Added

- **`~/clients`: one private repo per client.** `bin/new-client <name>` creates `~/clients/<name>` from the new `templates/client` (`CLAUDE.md`, `TASKS.md`, `brief/`, `.gitignore`), or adopts an existing folder without moving or overwriting anything: it tracks `brief/` and everything else, ignores every repo inside the folder at any depth (names with spaces included), stops before committing a file over 95 MB that `.gitignore` doesn't cover, removes its new `.git` if the first commit fails so a rerun starts clean, prints the command to finish if only GitHub fails, installs the secret-scan hook, and creates `client-<name>` on GitHub as private. `/new-client` wraps it. `new-app` ignores itself in an enclosing repo and commits that change, so `new-app <type> <name> --dir ~/clients/<client>` just works. `security-check` gains `client-remotes`: it fails if any client repo is public. `tasks-sync` finds client brains and the code repos inside a client's folder, looks one level into a plain folder that groups a few repos (never into a repo), and names brains that share a folder name by their path, so none overwrites another. `tests/new-client.sh` covers it in CI; `settings.json` asks before `new-client`, which creates a GitHub repo. The README's layout and the map diagram show the new folder.

- One ripgrep configuration for every agent and every shell. `dotfiles/ripgreprc` (linked to `~/.config/ripgrep/ripgreprc`) caps each printed line at 200 bytes with a preview and changes nothing about what matches; `dotfiles/zshenv` (linked to `~/.zshenv`) exports `RIPGREP_CONFIG_PATH`, because agents' shells are non-interactive and never read `zshrc`. The global `CLAUDE.md` gains a **Searching** section: `rg`, never recursive `grep` (Claude Code's wrapped `grep` searches hidden files and ignores `.ignore`, so the two disagree); `rg -l` before reading; `--no-config` for a whole line. The `web`, `cli`, `desktop` and `mobile` scaffolds ship a `.ignore` for lockfiles, minified files and source maps. `bin/map-check` gains a `ripgrep` check (the linked config matches the repo's, and a non-interactive zsh sees `RIPGREP_CONFIG_PATH`). `claude-global/settings.json` asks before `rg --pre` and `rg --hostname-bin`, which run an arbitrary program and were covered by the plain `rg` allow rule.
- `ast-grep` in the base `Brewfile`, with a rule in the global `CLAUDE.md`'s **Searching** section: use it when the question is about syntax (every call to a function), since it matches real code and skips comments and strings; `rg` stays the default, and is still needed for extensionless scripts, which `ast-grep` skips.
- [Agent Reach](https://github.com/Panniantong/Agent-Reach) on every machine, for the platforms the `bin/` wrappers don't cover: YouTube, GitHub, RSS, and social channels you opt into. `setup-tools.sh` gains an `agent-reach` step that installs it with `uv tool` from a pinned commit (`AGENT_REACH_COMMIT`), adds `yt-dlp` and `mcporter` with Exa, and writes its skill to `~/.claude/skills/agent-reach`. Only zero-config channels are installed. Channels that need a cookie, a key or a logged-in browser keep that secret in `~/.agent-reach/config.yaml`, outside Bitwarden, so they are the user's opt-in: `/setup` explains the trade and the user runs `agent-reach configure` themselves. Wired through `bin/map-check` (a new `agent-reach` check: installed from the pinned commit, `yt-dlp` and `mcporter` on PATH, the skill present, `doctor --json` for the core channels), `bin/security-check` (`config.yaml` must be mode 600 and outside any repo), `claude-global/settings.json` (allow `agent-reach doctor`, ask before `install`, `configure` and `uninstall`, deny reading `config.yaml`), the global `CLAUDE.md`, `/setup` phase 6, the example machine file, the README and `docs/TEMPLATE-DECISIONS.md`. `tests/setup-tools-dry-run.sh` covers the step with `uv` and `npm` stubs.

### Changed

- **The `Brewfile`'s sections say who each tool is for.** "Claude works better with these" listed `fzf`, `bat`, `eza`, `git-delta` and `tlrc`, which only a person at the terminal uses; they now sit with the shell tools under "For you at the terminal — Claude doesn't use these". `jq` and `coreutils` move to "Needed by the setup itself", because every hook parses its input with `jq` and two hooks call `gtimeout`. `age` and `sops`, marked optional inside the setup section, get their own "Optional" heading. Every tool Claude uses has a one-line comment saying what for. The package set is unchanged, so `map-check` sees no difference.
- **`dotfiles/zshrc` no longer aliases `ls` to `eza` or `cat` to `bat`.** Claude Code copies shell aliases into its Bash tool, where a model's `ls -lt` or `cat -A` then ran a tool that reads those flags differently or rejects them. `ll` stays; `eza` and `bat` are still installed under their own names. If you want the old behaviour in your own terminal, put the aliases in `~/.zshrc.local` under new names.
- `claude-global/settings.json` gains an `env` block — `PAGER=cat`, `GIT_PAGER=cat`, `GH_PAGER=cat`, `NO_COLOR=1` — applied to every command Claude runs, so nothing pages and no colour codes reach the context. The global `CLAUDE.md` gains **Keeping output small**: `git status -sb`, `git diff --stat` before a full diff, `jq -c` field selection, `gh --json … --jq`.
- README Quick start says plainly that the repo name and the folder are two things: you choose the repo's name (the author's is `sys-admin`), and it is always cloned to `~/claude-computer`, because the hooks and permission rules assume that folder.

## [0.3.2] — 2026-09-19

A claim made true, a dry run that speaks, and a diagram that checks its own layout.

### Added

- `bin/library-push`: the one-way cold copy of `~/library/books` and `~/library/comics` (Calibre) to `r2:<bucket>/library/<name>/` that the README and the camera brain already claimed. Nothing in `bin/` pushed them before this — `camera-ingest`'s cold push only ever touched the shoot folder it had just ingested. Reuses `cc_r2_env` exactly as `archive-push` and `camera-ingest` do, so credentials come from Bitwarden and never touch argv or a config file; `rclone copy`, never `sync`, so nothing is ever deleted; `--dry-run`; a post-copy `rclone check --one-way`; skips cleanly, exit 0, when neither directory exists; excludes `*.db-journal` and `*-lock.*` (Calibre's `metadata.db` should be closed before a push, noted in the header). Wired into `bin/schedule` as an optional weekly job, `claude-global/settings.json`'s ask list, the README's Workflows table, and the camera brain's wording. `tests/library-push.sh` covers it with an rclone stub, in the style of `tests/vault-setup.sh`.

### Fixed

- `setup-tools.sh --only vscode --dry-run` printed nothing. `run code --install-extension "$ext" >/dev/null` swallowed `run`'s own dry-run echo, since the redirect applies to `run`'s output, not the (unrun) real command's; and when every extension was already installed, there was no output at all — no summary, nothing. Dry-run now prints the command that would run for each extension to install, and a "N already installed" summary; a real run stays quiet per extension except a one-line installed/failed result plus a final summary, and still exits non-zero if any install failed. This is the only step with the redirect-swallows-dry-run pattern; the others don't redirect `run`'s output. `tests/setup-tools-dry-run.sh` covers it.

## [0.3.1] — 2026-09-19

One private repo, shared by every machine you own — said once properly, and made hard to get wrong.

### Added

- `install.sh` asks one question when you give it no flags: what your private repo should be called, with `claude-computer` as the Enter answer. So the plain one-liner works for everyone and nobody has to know about `--name` first. If `gh` is already logged in it looks before it asks: an existing private `<you>/claude-computer` is offered as the default and named ("this machine will join that fleet"), and one that cannot be an instance — the template, or the public fork every contributor has — is named as unusable, not offered, and `sys-admin` suggested instead. A dry run with a terminal asks it too: a question changes nothing, and seeing the real name in the plan is the point of a dry run. `--yes`, `--name` and a run with no terminal never ask.
- A name that fails the suitability gate is a question rather than a wall. When the repo turns out to be a template or public — which can only be known after `gh auth login`, halfway through a run — an interactive run explains and asks for another name, up to three times. `--name` and scripted runs still exit 6, unchanged.
- The installer says which file this machine will be in the shared repo: `docs/machines/<host>.md`, from `scutil --get LocalHostName`, on both the create and the clone path. A hostname macOS made up ("Someones-MacBook-Pro", or anything very long) gets a note that machines are identified by hostname, not by repo name, and the one command that changes it — `sudo scutil --set LocalHostName mini`, which is the human's to run.
- [`docs/INSTALL.md`](docs/INSTALL.md#one-repo-for-the-whole-fleet) gains **One repo for the whole fleet**: why the fleet shares one private repo, the commands for machine one and machine two, the forked-contributor case, where per-machine identity comes from, why the directory is the same everywhere, and how to recover from two repos or a clone in the wrong place.
- `/setup` phase 1 shows the hostname and waits for a confirm-or-rename before it writes `docs/machines/<host>.md`, and says how many machines the repo already knows — on a second machine, the fleet this one is joining. The first prompt carries the same confirmation, in `docs/FIRST-PROMPT.md` and its byte-identical copy in the README.

### Changed

- **`--dir` defaults to `$HOME/claude-computer` whatever `--name` says.** It was `$HOME/$NAME`, so `--name sys-admin` quietly cloned to `~/sys-admin` — where the hooks' `CC_HOME` fallback, every `~/claude-computer/bin/…` rule in `claude-global/settings.json` and `/setup`'s own "`pwd` must be `~/claude-computer`" all stop pointing at anything. An _ask_ rule that matches nothing fails open, so the prompt you meant to get would not arrive. The directory is load-bearing; the repo name is not. Only an explicit `--dir` moves the clone now, and the preflight prints `repo: <owner>/<name> · directory: ~/claude-computer` so the two are never confused.
- The exit-6 messages suggest `--name sys-admin --dir ~/claude-computer` instead of `--name my-claude-computer`, and say to use the same name on every machine.
- The README's Quick start says what the question is and what the answer means: one repo for every machine, a second machine runs the same command and clones it. "The brain" ties a machine's identity to its hostname rather than the repo name. The second-machine paragraph is "the same install command", with `gh repo clone` kept as the by-hand alternative.
- `CONTRIBUTING.md` says that a fork is public and is not an instance, and how to make one that is.
- `tests/install-dry-run.sh` covers thirty-seven simulated machines, up from twenty-two: `--name` alone leaving the directory at `~/claude-computer`, an explicit `--dir` still winning, a second machine with the same `--name` taking the clone path, the repo-name question in ten shapes (the default, a name of your own, unusable names, an existing instance offered, a public fork not offered, `--yes` and no-terminal never asking, the re-ask after a failed gate, `--name` still exiting 6), and the hostname note firing only on a name macOS made up.

## [0.3.0] — 2026-09-19

One pasted command instead of four, a vault that is created rather than assumed, and a README that says who this is for.

### Added

- `install.sh` — the one-liner behind `https://claude-computer.com/install.sh`. It does what the README's four commands do (Xcode Command Line Tools, Homebrew, `gh` and its login, the Claude Code cask) and then creates your private copy of the template, checking each component first so it is safe to re-run. `--dry-run`, `--yes`, `--dir`, `--name`, `--public-clone`; `CC_INSTALL_TEMPLATE` for forks. It is self-contained — it runs before the repo exists on the machine, so it cannot source `lib/common.sh`. Documented in [`docs/INSTALL.md`](docs/INSTALL.md).
- `tests/install-dry-run.sh` — twenty-two simulated machines through `install.sh`, on a temporary `PATH` of logging stubs. The load-bearing assertions are that no mutating command appears in the stub log during a dry run, and that no `/usr/bin` Xcode shim is invoked before the Command Line Tools are installed. In CI, in the `shell` job.

- `bin/vault-setup` — creates the Obsidian vault the second brain needs and installs the three plugins it depends on, instead of assuming them. `templates/vault/` into `$CC_VAULT` (default `~/vault`) as a git repo with the gitleaks pre-commit hook and a first commit; then Obsidian Git, Dataview and Templater, each repo looked up by id in Obsidian's `community-plugins.json` registry and its `main.js`, `manifest.json` and `styles.css` taken from the latest GitHub release, verified against the manifest id and moved into place whole. Third-party code that Obsidian runs with your notes open, so every source URL and version is printed and recorded in `.obsidian/plugins/VERSIONS.md`. `community-plugins.json` is merged; `app.json`, `daily-notes.json` and the plugins' `data.json` are written only where no file exists. Idempotent, with `--upgrade`, `--vault`, `--dry-run` and an explicit `--create-remote` that refuses a repo of that name that is already public. `/setup`'s brains follow-up calls it and must ask before `--create-remote`; `security-check` gains a `vault-remote` check that the vault's origin is private.
- `tests/vault-setup.sh` — eight simulated machines through `vault-setup` on stubbed `curl` and `gh`, a real `git` and a `gitleaks` stub that passes. It asserts that a dry run downloads nothing, that a directory which is not a vault is refused untouched, that a manifest with the wrong id installs nothing, that an existing `community-plugins.json` and `app.json` survive, and that a public repo stops `--create-remote` before `gh repo create`. In CI, in the `shell` job.

### Changed

- The README is repositioned to match the site: it is a GitHub template that sets up a Mac for a solo developer who works terminal-first in Claude Code — part stack, part organization, part process. The pitch now sits above the Quick start, with a byline and a link to [What's inside](https://claude-computer.com/whats-inside/), and a "Who's behind this" section near the end. The "IT help desk" framing is gone: a solo dev has no help desk, so the afternoons a solo dev loses go to Claude instead. The fleet it describes is the five machines it actually is.
- **A Claude Max subscription is the stated requirement**, not "Pro or Max". All-day sessions in auto mode are the whole point, and they outrun anything smaller. Changed in the README's Quick start, its Phase 0 and its Get started checklist. The `IMPORTANT` callout's statement about where auto mode is available is unchanged — it is a fact about Claude Code, not a requirement of this template.
- The README's Quick start leads with the one-line installer, `/bin/bash -c "$(curl -fsSL https://claude-computer.com/install.sh)"`, and says how to read it first and how to dry-run it. The four commands stay in [The build](README.md#the-build) as the by-hand path, with the `--template` fallback.
- The hero and build diagrams follow the Quick start. The hero terminal shows the installer one-liner as what a human types — broken after `-c` with a shell continuation, in a terminal card widened to fit the URL — then the handover, `cd ~/claude-computer && claude` and the prompt paste; its headline is "Paste one command.", with "or type the four by hand" below it. The build diagram's phase 1 is "One command", counted as "4 steps · or by hand": the four commands are still steps 10–13, because the installer performs them, so the 38 steps, the step 14 pivot and the fifteen rebuild steps are unchanged. Both SVGs' `<title>`/`<desc>` and both README `alt` texts describe the new images. The other three diagrams are byte-identical. The hero's eyebrow now reads `CLAUDE-COMPUTER`; it was still `AI-FIRST MACHINE SETUP`, the project's pre-0.2.0 name, because it is prose inside `render.py` and the rename never reached it. The build diagram's canvas widens to 1480px so every step label clears its pill by the padding it has on the left — `Create or clone`, `Google consent`, `Headless boxes` and `Link ~/.claude` were touching or crossing the border — and `render.py` now estimates each label's width at render time and exits 1 listing any that would not fit, so this cannot come back silently.
- The README stops making the same point three times near the top. The `> [!NOTE]` under the Quick start no longer repeats the pitch's "opinionated on purpose" and "change what doesn't fit"; it keeps only where the reasons live (`docs/TEMPLATE-DECISIONS.md`) and where to record your own (`docs/DECISIONS.md`). The long personal paragraph, which opened the same way as the pitch two paragraphs above it, moves into "Who's behind this", where it reads as biography.
- `orbstack` is in `Brewfile.dev` and `Brewfile.server` on purpose — a machine installs `Brewfile` plus exactly one role layer, so a headless Mac that is not a dev machine still needs containers. Each line now says so.
- `docs/SECRETS.md` calls the analytics item `claude-computer/posthog-<name>`, which is what `/new-app`, `bin/new-app` and every `templates/*/.envrc` actually use. It said `posthog-<app>`.
- The README's "What's in the box" gains `install.sh`, `lib/`, `tests/` and `vscode-extensions.txt`; `CLAUDE.md`'s "Where things are" gains the extension list, so the two tables agree.

### Fixed

- `bin/schedule list` diffs the job table in the script's header against `JOBS` and exits 1 naming both when they disagree. The list lived twice — the table `--help` prints, and the variable the script runs on — and two copies drift.
- `install.sh` runs the repo suitability check before it prints "the half-filled clone at … finished off" on the resume path, the same way it already does before "already exists on GitHub — cloning it instead". A remote that fails the gate gets a `!` line naming the problem and then the refusal (exit 6), instead of a promise the script breaks one line later.
- `install.sh` runs the repo suitability check before it prints the "already exists on GitHub — cloning it instead of creating it" line. A repo that fails the gate now gets a `!` line naming the problem and then the refusal (exit 6), instead of a promise the script breaks one line later.
- `tests/install-dry-run.sh` builds each case's `PATH` from a hermetic directory of symlinks to a named list of system tools, instead of ending it in `/usr/bin:/bin`. Ubuntu runners ship a real `gh` at `/usr/bin/gh`, so the case that simulates a machine with nothing installed was handed one; it passed on macOS only because `gh` is in `/opt/homebrew/bin` there. `gh`, `git`, `brew`, `claude`, `pbcopy`, `xcode-select`, `clang`, `python3`, `make`, `sw_vers` and `security` are stubbed per case or absent on purpose, and `curl` is stubbed for every case so nothing reaches the network.
- `install.sh` no longer invokes `/usr/bin/git` before the Command Line Tools are installed. On a Mac without them, `/usr/bin/git`, `/usr/bin/clang` and `/usr/bin/python3` are one shim binary that opens the "install developer tools" GUI dialog when run, so the preflight's git-identity check popped that dialog on a genuinely fresh Mac — under `--dry-run` too, which promises to change nothing and ask nothing. Presence is now decided from the developer directory on disk, and git and clang are executed only once the real binaries are there.
- `install.sh` waits for GitHub to finish copying the template. `gh repo create --template` returns before the new repo is populated, so the `gh repo clone` straight after it could produce an empty clone and then die with a misleading "not a copy of the template". It now polls for up to 60 seconds, and a clone of your own repo with no `CLAUDE.md` in it is recognised as resumable rather than refused with exit 4.
- `install.sh` qualifies `gh repo view` and `gh repo clone` with the account once it is known: a bare repo name can resolve against the current directory's git remote instead of the logged-in user.
- `install.sh` no longer takes the "already exists → clone" path on the name alone. On the template owner's account `claude-computer` _is_ the template, and on a contributor's it is most likely a public fork — either way the installer would have cloned a public repo as the user's private fleet brain, which holds a map of their machines. It now asks `gh` whether the repo is private and not a template, and stops with the new exit code **6** if it is not, before anything on the machine has changed. A private fork is allowed and said out loud. The same check covers the resume-from-empty-clone path, and a freshly created repo is confirmed private before it is cloned; an existing local clone with a public origin is warned about loudly rather than blocked, because `/setup` and the Stop hook have their own guard.
- `install.sh --dry-run` no longer needs a terminal. It changes nothing and asks nothing, so it works down a pipe (`curl … | bash -s -- --dry-run`) and says once that a real run needs a terminal. Real runs are still refused without one, with exit 2.
- The README's `## Unassigned` alert now says what `bin/tasks-sync` does — one Telegram alert a day while the pile holds more than ten, not a single ping as it passes ten — and the vault tree shows `sources/transcripts/`, where `/transcripts` files the raw transcript.

## [0.2.1] — 2026-09-19

### Fixed

- `bin/camera-ingest`: the argument check is an `if`, not `A && B || C` — Ubuntu's shellcheck reports SC2015 on that form, which failed the first CI run.
- `.prettierignore` keeps Prettier out of `templates/`, where it rewrote the literal `__NAME__` scaffold placeholder to `**NAME**`.

## [0.2.0] — 2026-09-19

Pre-launch hardening pass.

### Changed

- Renamed the project to `claude-computer`. It was formerly `ai-first-machine-setup` (this template's repo) and `system-manager` (the name every private instance cloned it under). The instance clone path, the Bitwarden item prefix, the Keychain service, the launchd label prefix and log directory, the `/etc` backstop path, and every `sm_*`/`SM_*` identifier in `lib/common.sh` and `lib/sm.py` (now `lib/cc.py`) all follow: `~/system-manager` → `~/claude-computer`, `system-manager/<item>` → `claude-computer/<item>`, `sm_*` → `cc_*`, `SM_*` → `CC_*`. There is no installed base yet, so this ships with no migration path — instances created before this release must re-home themselves by hand.

### Security

- The Bitwarden session token no longer reaches a command line when it is stored: the macOS Keychain write goes through `security -i` (commands on stdin) instead of `security add-generic-password -w "$token"`, whose argument any process can read with `ps`.
- Deny rules for the direct routes to that token — `security find-generic-password`, `dump-keychain`, `security export`, reads of `~/Library/Keychains`, `bw unlock`, `secrets-unlock --export`.
- The unattended `daily-note` job is constrained rather than trusted: `--allowedTools` limits it to `Read,Edit,Write,Glob,Grep` plus `git status`/`add`/`commit`, and `~/vault` is its working directory. It is the only job that runs Claude with nobody watching.
- `archive-push --delete-local` asks before each `rm -rf`, through `cc_confirm`, which answers no when there is no terminal. `--yes` carries an answer already given; `/archive` passes it only after the user has.
- The `map-check` job writes its report to a `mktemp` file instead of a fixed `/tmp/cc-map-check.txt`.

### Fixed

- `setup-tools.sh` and `new-app` set `fail=1` inside loops on the right of a pipe, where the subshell threw it away and both scripts exited 0 after a failed step. They read from process substitutions now.
- `new-app` ran the Tauri scaffolder in the caller's directory rather than the parent it was asked for, and a trailing `[ -d … ] && …` under `set -e` could exit 1 with no message.
- `setup-tools.sh` matched comment lines with `\s`, which BSD grep does not support.
- `/setup` installs `jq` in phase 4, before linking the hooks — every hook parses its stdin with `jq`, and `brew bundle` is two phases later.
- Scaffold placeholders are `__NAME__`, not `{{name}}`, which collided with just's own `{{…}}` interpolation in `templates/cli/justfile`.
- Three dead locals and an f-string with no placeholders in `docs/diagrams/render.py`; the rendered SVGs are unchanged.

### Added

- `camera-ingest` reads `CC_CAMERA_EXTS`, defaulting to RAF CR2 CR3 NEF ARW DNG ORF RW2 MOV MP4, instead of hard-coding one body's `RAF`/`MOV`.
- `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md` (Contributor Covenant 2.1), `SECURITY.md`, issue forms for bugs and for `/setup`, a pull request template, and `.github/workflows/ci.yml` — shellcheck, `bash -n`, `--help`, JSON and YAML validation, and ruff. `ruff.toml` records which style rules this codebase breaks on purpose.
- README: honest prerequisites (a recent macOS, Apple silicon versus Intel, running the `brew shellenv` lines the Homebrew installer prints, a fallback for `gh` without `--template`), and a "What this does not protect against" paragraph under Trust.
- The missing rows in the `CLAUDE.md` "Where things are" table: `lib/`, `setup-tools.sh`, `.githooks/`, `docs/SECRETS.md`, `docs/TEMPLATE-DECISIONS.md`, `CHANGELOG.md`, `UPSTREAM`.

## [0.1.0] — 2026-09-16

First public release.

### Added

- Repo layout: root brain (`CLAUDE.md`), `TASKS.md`, `claude-global/`, layered Brewfiles, dotfiles, `macos-defaults.sh`, `templates/`, `docs/`.
- Tier 1 scripts: `secrets-unlock`, `tg-send`, `tasks-sync`, `map-check`, `security-check`, `wt`.
- Service wrappers: `tavily`, `firecrawl`, `jina`, `exa`; Google wrappers `gcal`, `gmail`, `gdrive`.
- `browse`: headless Chromium via Playwright — markdown, screenshot or PDF; persistent profiles for logged-in pages. `setup-tools.sh` installs Playwright and its Chromium.
- Pipelines: `new-app` (web scaffold with Playwright e2e), `feeds-sync` (falls back to `browse` for dynamic pages), `archive-push`, `archive-pull`, `camera-ingest`, `resources-sync`.
- Voice pipeline: `macparakeet` cask, `transcripts-sync` (MacParakeet database → `vault/inbox/transcripts/`, cursor + id idempotency, launchd WatchPaths agent), `/transcripts` job; `## Unassigned` overflow in `tasks-sync` and `/review`.
- Slash commands: `/setup`, `/new-app`, `/archive`, `/retrieve`, `/inbox`, `/transcripts`, `/today`, `/review`, `/graduate`, `/upstream`, `/rotate`.
- Hooks: SessionStart (pull, unlock prompt, tasks-sync), Stop (push `docs/`), Notification (`tg-send`).
- Pre-commit secret scan (gitleaks); template guard against committing machine files.
- README with hand-drawn light/dark diagrams generated by `docs/diagrams/render.py`.
- Permission mode: auto, with explicit ask and deny rules.

[Unreleased]: https://github.com/narendranag/claude-computer/compare/v0.9.0...HEAD
[0.9.0]: https://github.com/narendranag/claude-computer/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/narendranag/claude-computer/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/narendranag/claude-computer/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/narendranag/claude-computer/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/narendranag/claude-computer/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/narendranag/claude-computer/compare/v0.3.2...v0.4.0
[0.3.2]: https://github.com/narendranag/claude-computer/compare/v0.3.1...v0.3.2
[0.3.1]: https://github.com/narendranag/claude-computer/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/narendranag/claude-computer/compare/v0.2.1...v0.3.0
[0.2.1]: https://github.com/narendranag/claude-computer/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/narendranag/claude-computer/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/narendranag/claude-computer/releases/tag/v0.1.0
