# Packs

The core is what one Mac needs in its first hour. A pack is an optional set of tools and Claude skills that ships in the product, off until you turn it on. Turning one on checks what it needs, links its tools next to the core's, enables its Claude plugin and installs any scheduled jobs. Turning it off undoes each of those steps.

A pack is a folder in the release, `packs/<name>/`. Which packs your instance has on is a list in `packs.toml`, in your instance.

## Turning packs on and off

```text
claude-computer pack list
claude-computer pack add research
claude-computer pack remove research
claude-computer pack doctor [research]
```

`pack list` shows every pack in the release you run, with its summary and whether it is on. `--json` prints the same as data.

`pack add NAME` does these steps, in order, for the pack and for every pack it needs (the needed ones first). A pack that needs a pack that needs it back is refused.

| Step       | What it does                                                                                                                                                                                  |
| ---------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| brew       | Lists the Homebrew packages that are missing and installs them only after you answer yes (`--yes` answers it). With no terminal and no `--yes` it installs nothing and tells you the command. |
| secrets    | Names each secret that is not set, with the exact `secrets set name.field` command for you to run. It never sets one, never decrypts the store and never asks for a value.                    |
| accounts   | Prints each account the pack needs as "not checked: you need …". Nothing can check an account, so nothing says it is fine.                                                                    |
| packs.toml | Adds the pack to `enabled`, editing the text so your comments stay.                                                                                                                           |
| tools      | Writes a wrapper for each tool in the pack's `bin/` into the same folder as the core's, so they are on your PATH by name. A pack's tool never replaces a core one.                            |
| settings   | Rebuilds `~/.claude/settings.json` with `settings-build`, which enables the plugin `operator-NAME` (the marketplace is the release itself).                                                   |
| plugin     | Installs that plugin in Claude Code.                                                                                                                                                          |
| jobs       | Installs each of the pack's jobs as a launchd agent through `schedule`.                                                                                                                       |

It ends with what it changed, what is left for you, and the command that undoes it. Running `add` again on a pack that is on repairs the wiring and changes nothing else.

`pack remove NAME` is the reverse: it removes the jobs, turns the pack off in `packs.toml`, rewrites the wrappers and settings, and uninstalls the plugin. It refuses while another pack that is on needs this one. It leaves Homebrew packages, secrets and your machine record alone, because they are yours.

`pack doctor [NAME]` checks each pack that is on: its place in the release, the packs it needs, its Homebrew packages, its secrets (set or not, read without decrypting), its tools linked, its plugin enabled and installed, and its jobs loaded. Every row says ok, problem or not checked, and a thing that cannot be checked is never ok. The core `claude-computer doctor` reports the same rows. `update` and `rollback` rewrite the wrappers for the packs you have on; a pack the new release does not have is a problem that `doctor` names, and `update` warns before it switches.

## What is in a pack

```text
packs/research/
  PACK.toml          what the pack is and what it needs
  bin/               its tools, one executable each
  lib/               code its tools share (optional)
  tests/             its tests: tests/*.sh, run by CI when the pack or the core changed
  plugin/            Claude's side, as the plugin operator-research
    .claude-plugin/plugin.json
    skills/<skill>/SKILL.md
    commands/<command>.md
```

Its tools follow the same contract as the core's (`docs/DEV-GUIDELINES.md`, "CLI tools"): one file, `--help` first, `--json` where there is data to give, the shared exit codes, secrets only through `cc.secret` or `cc_secret`. A tool in `packs/<name>/bin/` finds the shared `lib/` of the product three folders up, which is the bootstrap line `tests/paths.sh` allows there. A pack with a `lib/` of its own (the google pack's `google_auth.py`) adds one line for the folder beside its `bin/`, after the product's: `sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "lib"))` in Python (the line the core's tools use), `. "$(dirname "$0")/../lib/<name>.sh"` in bash (the storage pack's `r2.sh`).

The plugin is named `operator-<name>`, is listed in the root `.claude-plugin/marketplace.json` with `"source": "./packs/<name>/plugin"`, and carries the pack's version, so Claude Code sees an update when you change the pack. It has `skills/` or `commands/` or both. One plugin per pack means turning a pack off really removes its skills.

## `PACK.toml`

```toml
schema = 1                      # optional; 1 is the only version
name = "research"               # the folder's name: lowercase letters, digits, '-'
summary = "Web search and a headless browser."
version = "1.0.0"               # MAJOR.MINOR.PATCH; also the plugin's version

[needs]
packs = []                      # other packs this one needs
brew = ["jq"]                   # Homebrew packages
secrets = ["tavily.api_key"]    # names in the secrets store, as name.field
accounts = ["A Tavily account, for the API key"]   # free text; never checked

[[job]]                         # zero or more, in the shape `schedule define` takes
name = "digest"                 # lowercase letters, digits, '-'; not one of schedule's own
schedule = "daily:06:00"        # interval:SECONDS, daily:HH:MM, weekly:DAY:HH:MM (Sunday is 0) or watch:PATH
command = "digest --quiet"      # run under zsh -lc, with the pack's and the core's tools on PATH

[notify]                        # optional: a channel for `notify --urgent`
channel = "bin/tg-send"         # one of the pack's tools, called as: tg-send "text"

[ci]
keep = ["packs/research/*"]     # globs that count as this pack's code, so a commit touching only them runs its tests
```

| Key              | Required | Meaning                                                                                                                                                                             |
| ---------------- | -------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `name`           | yes      | Must equal the folder's name.                                                                                                                                                       |
| `summary`        | yes      | One line, shown by `pack list` and in `docs/TOOLS.md`.                                                                                                                              |
| `version`        | yes      | Bump it when the pack's files change, because it is the plugin's version.                                                                                                           |
| `needs.packs`    | no       | Packs turned on with this one. A pack cannot be turned off while one that needs it is on.                                                                                           |
| `needs.brew`     | no       | Homebrew formulae or casks. Presence is `brew list --versions`.                                                                                                                     |
| `needs.secrets`  | no       | `name.field` in `secrets/secrets.yaml`. A value is set when the store has an encrypted one; the reader looks at the file's layout and never decrypts.                               |
| `needs.accounts` | no       | Plain words, for the person: "a Cloudflare account". Always "not checked".                                                                                                          |
| `notify.channel` | no       | A tool of the pack, as `bin/<tool>`. `notify --urgent` calls it with the text, once the message is logged and the banner is shown. See "Notify channels" below.                     |
| `ci.keep`        | no       | Globs that count as this pack's code. Each must be covered by `CI_KEEP` in `.github/workflows/ci.yml` (`packs/*` covers the pack's own folder); `tests/plugin-layout.sh` checks it. |

`lib/contracts.py` reads the file with `read_pack_manifest`, which returns the usual statuses (`ok`, `missing`, `broken`, `newer`). A newer `schema` is `newer` and a pack with a manifest that is not `ok` cannot be turned on. Unknown keys are ignored.

## Notify channels

`notify` logs every message, shows a banner for an urgent one, and then calls the channel of every pack that is on and declares one, in the order `packs.toml` lists them: `<tool> "text"`, with a minute to answer. A channel that fails, or is missing, is named on stderr and never fails `notify`: the message is already in the log. A message that is not urgent reaches no channel. A hook or a script that wants to tell the user something calls `notify`, never a pack's tool, so it works with the pack off.

## `packs.toml`

Your instance's list of packs that are on:

```toml
enabled = ["research"]
```

`pack add` and `pack remove` edit this one line as text; you can edit it by hand and run `claude-computer install` to make the wrappers and plugins match. Nothing is on by default. Like `PACK.toml`, it is configuration, not one of the seven files in `docs/CONTRACTS.md`.

## Tests and CI

Each pack's `tests/*.sh` run offline in the product's CI, dealt out among the same shards as the core's tests by `lib/ci/shard.sh`, when anything under `packs/` or the core changed. The `pre-push` hook runs a pack's tests, `tests/packs.sh` and `tests/plugin-layout.sh` when you push a change under `packs/<name>/`. `tests/packs.sh` drives the commands above against a toy release; `tests/plugin-layout.sh` checks every pack's manifest, plugin and marketplace entry; `tests/tools-list.sh` checks that `docs/TOOLS.md` lists each pack's tools under the pack and that each answers `--help`.

## The packs

| Pack             | What it adds                                                                                                                                                                                                                                                                                          |
| ---------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `research`       | `tavily`, `exa`, `firecrawl` and `browse`, and a skill that picks one.                                                                                                                                                                                                                                |
| `google`         | `gcal`, `gmail`, `gdrive`, `gtasks` and `analytics` (GA4, Tag Manager), and a skill for them.                                                                                                                                                                                                         |
| `vault`          | `vault-setup`, `vault-nightly`, `vault-lint`, `capture`, `transcripts-sync`, `tasks-sync` and `commitments`; `/inbox`, `/transcripts`, `/today` and `/graduate`; the skill for audio; the vault's jobs.                                                                                               |
| `storage`        | `archive-push`, `archive-pull`, `camera-ingest` and `resources-sync`; `/archive` and `/retrieve`; the scaffolds for the archive, the camera library and the resources; one hourly job.                                                                                                                |
| `telegram`       | `tg-send`, and the channel that makes `notify --urgent` reach your phone.                                                                                                                                                                                                                             |
| `app-cloudflare` | `new-app web`, `ssr` and `site` (Workers and D1, deploy only on green CI, a health route that names what is missing, errors to any Sentry-compatible DSN), `https-check`, `stage` (each repo's maturity stage as a GitHub topic, [`STAGES.md`](STAGES.md)), and the skills `cloudflare-app` and `d1`. |
| `app-native`     | `new-app mobile` (Expo, React Native) and `desktop` (Tauri v2): Biome, vitest and typecheck set up, the app id a `com.example.<name>` placeholder, a bundle step that needs no account, and the skills `expo-app` and `desktop-app`. Store accounts, signing and notarizing stay yours.               |
| `fleet`          | `fleet add`, `list` and `check` for other machines, `fleet-probe` (a read-only snapshot over ssh), `/machine-add`, the skill `fleet`, and the Machines list on the console's This Mac page.                                                                                                           |
| `homepage`       | A richer console Home (clocks for other places, a brains grid with buttons, search, and with other packs on, a calendar and the tailnet's devices) and a live page of your Claude sessions with their subagents, messages and usage. No tool of its own; the skill `homepage`.                        |

More packs move out of the core one at a time; `claude-computer pack list` shows what your release has. A pack's code, scaffolds and tests all live in its folder: `templates/` for what its tools copy out (the vault's skeleton, the analytics defaults), `plugin/hooks/hooks.json` for a hook its plugin brings (the vault's).
