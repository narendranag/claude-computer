# The first session

The installer ends by running `claude-computer setup`, a script that does everything a script can: it names the Mac, makes your instance and its private repo, checks the Homebrew packages, makes the secrets store and this Mac's machine record, links the dotfiles, builds Claude's settings and adds the plugin. What is left for Claude is the part only you can do.

Open Claude Code in your instance, in auto mode (the status line reads ⏵⏵ auto mode on; Shift+Tab cycles the modes, and never _bypass permissions_):

```bash
cd ~/claude-computer && claude
```

Then type:

```text
/setup
```

`/setup` runs `claude-computer setup` again and goes through what it lists under **Needs you**, one item at a time, in order: the sign-ins, the paper backup key for the secrets store, FileVault and the firewall, your git name and email, which folders to register as brains, and anything `map-check` reports. For each it says what the item is and why, gives the exact command, and waits until you say it is done.

You do every login and every step that handles a password, in a terminal of your own. Claude never asks you to paste a key into the conversation, and it asks before anything destructive, anything that touches credentials and anything that costs money.

When the list is empty, start the console, a few local pages over your brains, tasks and dashboards:

```bash
console open
```

**On a second Mac** it is the same: run the installer, then `/setup`. Setup uses the private instance repo you already have. To have one Mac look after others over ssh, turn on the fleet pack (`claude-computer pack add fleet`; see [`PACKS.md`](PACKS.md)).

The installer, its flags and what it changes: [`INSTALL.md`](INSTALL.md).
