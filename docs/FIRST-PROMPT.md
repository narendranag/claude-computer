# The first session

This file used to hold a prompt you pasted into Claude Code, and the installer copied it to your clipboard. In 1.0 the work that prompt described — naming the machine, making your instance, the secrets store, the machine map, the settings and the plugin — is `claude-computer setup`, a script, which the installer runs for you at the end. There is nothing to paste.

What is left for Claude is the part only you can do. Open Claude Code in your instance, in auto mode (the status line reads ⏵⏵ auto mode on):

```bash
cd ~/claude-computer && claude
```

Then type:

```text
/setup
```

It is a short command for the steps only you can do: the sign-ins, the backup key and the macOS permissions. Claude asks before anything destructive, anything that touches credentials, and anything that costs money; you do every login and every step that handles a password yourself.

**On a second machine** it is the same: run the installer, then `/setup`. Your instance already knows the fleet.

The installer, its flags and what it changes: [`INSTALL.md`](INSTALL.md).
