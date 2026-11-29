---
description: Bring this machine into the fleet (new machine, or first run of a fresh instance)
argument-hint: "[--dry-run]"
---

Set up this machine as part of the fleet. Follow `CLAUDE.md` in this repo throughout. If `$ARGUMENTS` contains `--dry-run`, do every read and check but **change nothing**: print each command you would run and each file you would write, then stop.

Before each numbered phase, tell me in three lines what you are about to do and what you need from me.

**Paths.** The repo must live at `~/claude-computer`; hooks, permissions and `PATH` all assume it. `bin/` is not on this shell's `PATH` until phase 6 and a new shell, so until then always call scripts as `./bin/<name>` from the repo root.

**Resuming.** Phase 4 ends with a restart of Claude Code. Before it, write `- [ ] Resume /setup at phase 5 (<host>)` under `## Now` in `TASKS.md`. When `/setup` starts, check `TASKS.md` for a resume line and continue from that phase, then tick it.

## 0. Where are we

- `pwd` must be `~/claude-computer`. If it isn't, stop and tell me to move the clone there (`mv <path> ~/claude-computer`) and restart Claude in it.
- `git remote -v`, `ls docs/machines/`, `gh auth status`.
- Ask me for my name and git email. Copy `dotfiles/gitconfig` to `~/.gitconfig` (back up an existing one to `~/.gitconfig.backup-<date>` and carry over anything personal from it), filling `{{git_name}}` and `{{git_email}}`. Git needs an identity before the first commit below.
- Install the secret scanner before any commit: `brew install gitleaks`, then `git config core.hooksPath .githooks` (this also turns on the pre-push hook, which runs CI's checks on what you push).
- **If a `.template` file exists**, this is a fresh copy of the public template becoming your private instance. Check `gh repo view "$(git remote get-url origin)" --json visibility` says `PRIVATE` — stop if it doesn't (name origin: with an `upstream` remote, a bare `gh repo view` reports the public template). Then, after I confirm: delete `.template`; remove the `docs/machines/*` lines and the secrets-store block (from `# The secrets store` to `# end of the secrets-store block`) from `.gitignore`, so machine files, `secrets/secrets.yaml`, `secrets/backup.pub` and `.sops.yaml` can be committed; add the template as a fetch-only remote using the URL in `UPSTREAM` (`git remote add upstream "$(cat UPSTREAM)" && git remote set-url --push upstream DISABLED`); commit `[<host>] instance: initialise from template` and push. `origin` is still HTTPS here, which `gh` authenticates; phase 2 switches it to SSH.

## 1. Identity

- Host: `scutil --get LocalHostName`. Hardware: `system_profiler SPHardwareDataType`. OS: `sw_vers`. CPU: `uname -m` (Apple silicon or Intel changes what installs).
- **Show me the hostname and say it is this machine's name in the fleet** — `docs/machines/<host>.md`, and every commit tagged `[<host>]`. Ask me to confirm it or rename the machine before you write anything. Renaming is mine to do: `sudo scutil --set LocalHostName <name>`; wait, then read the hostname again.
- Say how many machines this repo already knows: the files in `docs/machines/` other than `_example.md`, by name. On a second machine that is the fleet this one is joining, and one shared repo is the point.
- If `docs/machines/<host>.md` exists, read it and treat this as a **rebuild**: skip questions it already answers.
- Otherwise ask me: role (client / build / server), one-line purpose, and whether sshd should be on. Write `docs/machines/<host>.md` from `docs/machines/_example.md`; add a row to `docs/FLEET.md` with `—` for the Tailscale name and Brewfile layers (filled in phases 3 and 6); append the decision to `docs/DECISIONS.md`.

## 2. SSH key and GitHub

- `ssh-keygen -t ed25519 -C "<host>" -f ~/.ssh/id_ed25519 -N ""` only if no key exists. One key per machine, never copied. Ask me whether I want a passphrase (then I run the command myself).
- `gh ssh-key add` needs the `admin:public_key` scope. If `gh auth status` doesn't list it, I run `gh auth refresh -h github.com -s admin:public_key` (a browser step). Then `gh ssh-key add ~/.ssh/id_ed25519.pub --title "<host>"`.
- Trust GitHub's host keys from GitHub's API, not from a first-connection prompt nobody can answer: `gh api meta --jq '.ssh_keys[]' | sed 's/^/github.com /' >> ~/.ssh/known_hosts`.
- Switch `origin` to SSH (`git remote set-url origin git@github.com:<user>/claude-computer.git`), `git push`, and confirm it worked.

## 3. Tailscale

- `brew install --cask tailscale-app` if missing. I log in with the identity provider I chose for the tailnet. Record the Tailscale name in the machine file and `FLEET.md`.

## 4. Global Claude config

This comes before secrets so the deny rules (no `sops decrypt`, no reading `~/.config/sops/`) are in force from here on.

- **`brew install jq` first.** Every hook in `claude/hooks/` parses its stdin with `jq`, and phase 6's `brew bundle` is still several phases away. Install the plugin before `jq` exists and the hooks run without a session id, so the Stop hook can't tell a long turn and the Notification hook sends an empty message.

Claude's side is a **plugin**: `claude/` (`.claude-plugin/plugin.json`, `RULES.md`, `commands/`, `agents/`, `hooks/hooks.json`, `skills/`), listed by the marketplace at this repo's root (`.claude-plugin/marketplace.json`). Nothing is linked into `~/.claude`, which also holds session transcripts and state that must never enter a repo, so there is no `~/.claude/CLAUDE.md`, `commands` or `hooks` link to make. If I have a link of that kind from an earlier version (`ls -l ~/.claude`), show it to me and, once I agree, move it to `~/.claude/backup-<date>/`; my own `~/.claude/CLAUDE.md`, commands and hooks stay mine, and the plugin's work beside them. The working rules reach every session from the plugin's SessionStart hook (`claude/RULES.md`), not from a `CLAUDE.md`.

`~/.claude/settings.json` is **built, not linked**: `./bin/settings-build` writes it from `settings/base.json` (the template's; never edit it here) and `settings.overlay.json` at the repo root (mine: what I add, change or take out, each removal with a reason). It also declares this repo as the `claude-computer` marketplace and enables `claude-computer@claude-computer`. If I already have a `~/.claude/settings.json` with permissions or preferences of my own, copy it to `~/.claude/backup-<date>/` first, then `./bin/settings-build --adopt --from ~/.claude/backup-<date>/settings.json` folds the difference into the overlay; show me the overlay, have me give every removal a real `why`, and only then `./bin/settings-build --force` (or `--replace-link` if it was a link). Commit the overlay.

Then add the marketplace and install the plugin, with the CLI, not by hand:

```
claude plugin marketplace add ~/claude-computer
claude plugin install claude-computer@claude-computer --scope user
```

Neither asks anything. Claude Code copies the plugin into its cache for the version in `claude/.claude-plugin/plugin.json`, so after a `template-pull` run `claude plugin marketplace update claude-computer` and `claude plugin update claude-computer@claude-computer`, then restart Claude Code.

Write the resume line in `TASKS.md` (see top), commit, and tell me to restart Claude Code in `~/claude-computer`. After the restart, confirm the status line shows auto mode. If auto mode isn't available on this account or model, the session starts in Manual; tell me, and carry on — the ask and deny rules work the same.

## 5. Secrets

Machine secrets live in `secrets/secrets.yaml`, encrypted with sops to one age key per machine plus a paper backup key (`docs/SECRETS.md`). You never decrypt anything; I type every value.

- `brew install age sops` if missing (`sops --version` must be 3.11 or newer).
- **The fleet's first machine** (no `secrets/secrets.yaml` yet): ask me, then `./bin/secrets init --first`. It makes this machine's key at `~/.config/sops/age/keys.txt`, records `age_recipient:` in the machine file, writes `.sops.yaml`, creates the empty store and commits. Then **I** run, in a terminal, `./bin/secrets backup-key` — I write the paper key down by hand twice and keep the sheets in two places — and `./bin/secrets backup-verify`. Wait until I say both are done.
- **Any later machine**: ask me, then `./bin/secrets init`. Tell me to run `git pull && secrets admit <host>` on a machine that can already read the store; then `git pull` here.
- Verify with `./bin/secrets status` (key mode 600, `recipient: yes`).
- Values: **I** run `./bin/secrets set <name>.<field>` in a terminal for each (the prompt is hidden). If I have a plaintext dotenv file, you may show the mapping with `./bin/secrets import-env <file> --dry-run`, then ask before running it without `--dry-run`; afterwards I delete the plaintext file. `./bin/secrets check` lists what is still missing, by name only: put those in `TASKS.md` under `## Later` with the service each one unlocks.
- Record in the machine file: under **Keys**, `Secrets: sops + age, key ~/.config/sops/age/keys.txt`; under **Sensitive locations**, `~/.config/sops/age/`.

## 6. Environment

- **Show me what's about to install first.** Print the casks in `Brewfile` and the role layer, and ask which apps I don't want; comment those lines out in this instance (and note why in `DECISIONS.md`). Then `brew bundle --file Brewfile` and the role layer (`Brewfile.dev` for machines that build software, `Brewfile.server` for headless Macs). Warn me before casks that need a password. Record the layers in the machine file and `FLEET.md`.
- Link `dotfiles/` (map in `dotfiles/README.md`; existing files → `*.backup-<date>`). `gitconfig` was copied in phase 0. If I already have a `~/.zshenv`, show it to me and merge rather than replace: it is read by every shell on the machine. Confirm with `zsh -c 'echo $RIPGREP_CONFIG_PATH'`, which must print the linked `ripgreprc`.
- `./setup-tools.sh --dry-run`, then for real: oh-my-zsh, mise runtimes, **Playwright + its bundled Chromium** (headless browsing for `bin/browse` and e2e tests), **Agent Reach**, the `macparakeet-cli` link, VS Code extensions, the daily `brew autoupdate` agent.
- The same run installs **Agent Reach** (pinned to a commit), `yt-dlp` and `mcporter` with Exa, and its skill in `~/.claude/skills/agent-reach` — zero-config channels only. Confirm with `~/.local/bin/agent-reach doctor` (the full path: `~/.local/bin` is not on this session's PATH until a new shell reads the linked `zshrc`): web, YouTube and RSS show available; GitHub and Exa search show as configured but not verified live, which is expected. Then show me the optional channels `doctor` lists and ask which I want. Each one stores a cookie or key, or drives a logged-in Chrome, so tell me the trade — a secret on disk outside the secrets store, and a ban risk that makes a secondary account sensible — and record my answer in `DECISIONS.md`. I run `agent-reach configure <key>` in a terminal myself, with no value on the command line, so the prompt hides it. Record `~/.agent-reach/` under **Sensitive locations**.
- Confirm `./bin/browse https://example.com` prints markdown. Record `~/.config/browse/profiles/` under **Sensitive locations** in the machine file.
- **MacParakeet** (Apple silicon only — skip on Intel): three human steps in the app — tell me each one and wait: grant **Microphone**; grant **Screen Recording** (system audio for meetings); download the **Parakeet v3** model when onboarding offers it. Verify with `macparakeet-cli health --json` (database ok, `parakeetModelVariant: v3`). Ask whether I want its telemetry off (`macparakeet-cli config set telemetry off`). Then `./bin/schedule install transcripts-sync`, and record the job and `~/Library/Application Support/MacParakeet/` under **Sensitive locations**.
- **darktable** (optional — only on a machine that will run the camera brain): ask me. If yes, it is a human step: download it from https://www.darktable.org/install/, open it once, and allow it in System Settings → Privacy & Security → **Open Anyway**. Homebrew disabled its cask because the build fails Gatekeeper, so it is not in `Brewfile.dev`. Record it in the machine file under installed outside brew.
- **Ghostty + herdr** (linked above): tell me to quit Ghostty (⌘Q) and reopen it — every window now opens into one herdr session, whose sidebar shows each agent working, blocked, done or idle. Two human steps, each when macOS asks: allow **Notifications** for Ghostty (herdr's "agent is done / needs you"), and the first ⌥Space asks for **Accessibility** (the global quick terminal). Confirm with `herdr status`. The ⌘ keymap is in the comments of `dotfiles/ghostty.config`; a plain shell comes back by commenting out its `command` line.
- `./macos-defaults.sh --dry-run` — show me the list, then run it.

## 7. Protection

- **Firewall**: `sudo /usr/libexec/ApplicationFirewall/socketfilterfw --setglobalstate on` — I type the password.
- **FileVault**: if `fdesetup status` says off, I turn it on in System Settings → Privacy & Security, and store the recovery key in my password manager myself.
- **Time Machine**: ask me which target (external disk or a box on the tailnet); I enable it in System Settings. Record it in the machine file.

## 8. Verify and record

- A new shell now has `bin/` on `PATH`. `tg-send "hello from <host>"` — I confirm it arrived (skip if `telegram.token` is still missing).
- `map-check`. Fix the machine or the map until it is clean; `security-check` must pass.
- Update `docs/machines/<host>.md`, append decisions, tick the resume line, commit `[<host>] setup complete`, push.
- Folders, brains and workflows come next and are separate jobs. Add them to `TASKS.md` under `## Next`: create `~/clients`, `~/projects/_scratch`, `~/products` and `~/personal`; **the vault: `./bin/vault-setup`** — it creates `~/vault` from `templates/vault` and installs Obsidian Git, Dataview and Templater from Obsidian's registry, which is third-party code, so read what it prints; **ask me before passing `--create-remote`**, which publishes the vault to GitHub. It comes after phase 6, which installs the `obsidian` cask. Then the `~/archive`, `~/library/camera` and `~/resources` brains from `templates/`; ask whether I have clients: move each existing client folder into `~/clients`, then run `/new-client` for it; `schedule install` for tasks-sync, feeds-sync, the daily note and map-check, and on the vault's home machine (one only) `vault-nightly`, the night shift that files the inbox and transcripts with `claude -p`; and, on one machine only, ask me which, `capture` (phone and Gmail into the vault inbox), once `telegram.token` and `telegram.chat_id` are set. Tell me what is left.
- `vault-setup` ends with two steps nobody can script. Put both in `TASKS.md` under `## Next`: turn off Obsidian's restricted mode (Settings → Community plugins), and install the Obsidian Web Clipper extension saving to `inbox/`.
