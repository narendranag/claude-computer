# Ask by consequence

## What it means

Claude asks before anything whose consequence is hard to take back, and does not ask about the rest. The kinds that always ask are destructive actions, credentials, money and publishing, which includes anything public. A standing yes is a narrow, named, dated line in a `CLAUDE.md`; a past yes in a conversation is not one.

## Why

A prompt that is nearly always "yes" trains you to approve without reading. The decision log records this about `rclone`: read-only listings were most of the prompts, so the ask rule was split per verb, and every verb that writes, configures or exposes a link still asks. Few prompts, each one a real choice, keep the answers meaningful.

## How the product does it

- Claude Code runs in auto mode (`defaultMode: auto` in `settings/base.json`), where a classifier reviews each action. Never bypass permissions. Ask and deny rules still hold in auto mode.
- The base settings ask before `git push`, `rm`, `sudo`, every `rclone` verb that writes or configures, and `brew uninstall`. They deny force-push, `sops decrypt`, `secrets env`, reading the age key, `.env` files and browser profiles.
- Your own rules go in `settings.overlay.json`, and `settings-build` merges them with the base. It refuses to remove a deny rule, an ask rule that guards secrets, or any removal without a stated reason.
- A standing yes takes the form `(owner, YYYY-MM-DD) <exactly what is allowed>` and covers nothing near it.
- You do every login and every step that handles a password, in your own terminal; Claude never decrypts the secrets store.

The rules are in `claude/RULES.md`, under "Ask by consequence" and "Secrets". They are pattern matches on commands, not a sandbox, and the page says so where it matters.
