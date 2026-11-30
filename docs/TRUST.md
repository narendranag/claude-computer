# Trust

Claude Code runs in auto mode here, and auto mode is only sane with guard rails. This page says what they are and, as plainly, what they are not.

## What the product does

- **Auto mode, never bypass.** A classifier model reviews each action before it runs. [`settings/base.json`](../settings/base.json) sets `defaultMode: auto` and adds rules on top: `git push`, `rm`, `sudo`, `brew uninstall` and every `rclone` verb that writes or configures are on the ask list, which prompts even in auto mode; force-push, decrypting the secrets store, reading the age key, `.env` files and browser profiles are on the deny list, which blocks in every mode. Why the lists are shaped this way: [ask by consequence](principles/ask-by-consequence.md).
- **Your rules are an overlay.** Claude Code merges allow, ask and deny across settings files and lets none take a rule away. `settings-build` builds `~/.claude/settings.json` from the base and your `settings.overlay.json`, and refuses to remove a deny rule, an ask rule that guards secrets, or any rule without a stated reason.
- **One encrypted file for every machine secret.** `secrets/secrets.yaml` is encrypted with sops to an age key on each Mac plus a paper backup key, and the scripts decrypt one value at a time. Claude never decrypts it, a secret is never put on a command line, and there is no `.env` with keys. [`SECRETS.md`](SECRETS.md) lists every secret.
- **A secret scan on every commit.** Setup turns on the `gitleaks` pre-commit hook in your instance, and `new-app` scaffolds carry it too.
- **Private by default.** The instance's repo is private, scripted commits and pushes refuse a repo that is public or whose visibility cannot be read, and `security-check` fails if your instance's remote is public.
- **The unattended jobs are fenced.** Only the vault pack runs Claude with nobody watching. `daily-note` can edit only the vault and use a short list of tools; `vault-nightly` works in a worktree, refuses anything outside its allowed tools and merges only past a lint gate. A job you add that runs Claude should be fenced the same way, and say so in your `DECISIONS.md`.
- **Browser profiles are credentials.** The research pack's `browse` keeps logged-in sessions in `~/.config/browse/profiles/`, mode 700. They are denied to Claude in settings, and `security-check` fails if they sit inside a git work tree.

## What this does not protect against

The ask and deny rules are pattern matches on command strings, not a sandbox. They stop the obvious spelling of a thing, not every spelling: a command that reaches the same place by another route, such as a script, an alias or an interpreter, goes through.

Each Mac's age key sits unencrypted in `~/.config/sops/age/keys.txt` so that every script and hook can use it without an unlock. Any process you run can read it too, and denying Claude the commands that read it is a speed bump, not a boundary. `secrets revoke` re-encrypts the store, but git history keeps the old ciphertext, so revoking a machine means rotating its secrets at each provider.

The Stop hook commits and pushes `machines/` and `DECISIONS.md` at the end of every turn, so whatever went into the machine record during a turn you did not fully read is already on GitHub. And with the vault pack on, two jobs run Claude with no one at the keyboard.

None of this is an argument against the setup. It is an argument for the two things that bound the damage: a whole-machine backup that you control, such as Time Machine, and reading what the machine record says changed.

Security problems go through a private advisory, never a public issue: [`SECURITY.md`](../SECURITY.md).
