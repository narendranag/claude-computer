# Installing

One command, on a Mac you have just opened:

```bash
/bin/bash -c "$(curl -fsSL https://claude-computer.com/install.sh)"
```

## What you need

- **A Mac.** The installer is macOS only; a Linux machine exits 3. Apple silicon or Intel, with about 15 GB free and an administrator account, because Homebrew needs one.
- **A Claude Max subscription.** Claude Code in all-day sessions outruns anything smaller.
- **A GitHub account.** Setup makes your private instance repo with `gh`, and asks first.
- **Claude Code in auto mode**, with the template's ask and deny rules on top. You choose the mode yourself; see [`TRUST.md`](TRUST.md).

## In short

It puts the operator on the machine — Xcode's Command Line Tools, Homebrew, the GitHub CLI, Claude Code — then installs the product itself, `claude-computer`, and hands over to `claude-computer setup`, which makes your own instance. It checks what is already there and skips it, so it is safe to run on a machine that is half set up, and safe to run again after one that failed.

## The product and your instance are two things

**The product** is this repository's releases. The installer puts them under `~/.local/share/claude-computer`: one read-only folder per release, a `current` link to the one in use, and a `bin/` of small wrappers, one per tool. You never edit it, and an update never merges into it; it adds a new release folder and moves the link. `claude-computer update` and `claude-computer rollback` move between releases.

**Your instance** is yours: a small private repo at `~/claude-computer` with your machine map, your secrets store, your decisions and your own tools. `claude-computer setup` makes it, asks for what it needs, and never overwrites a folder that is already there. The installer does not create it, create a GitHub repo or clone anything into your home.

On your `PATH` your instance's `bin/` comes first, then the product's, so a tool of your own with the same name as one of the product's wins.

## Read it before you run it

You should. It is a shell script from the internet, and the whole premise of this repo is that you stay the one who decides.

```bash
curl -fsSL https://claude-computer.com/install.sh | less
```

That URL redirects to [`install.sh`](../install.sh) on `main` in this repo, so there is one source of truth and no separately hosted copy to drift or be tampered with independently. You can fetch it from either address:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/narendranag/claude-computer/main/install.sh)"
```

And you can see exactly what it would do, changing nothing:

```bash
/bin/bash -c "$(curl -fsSL https://claude-computer.com/install.sh)" -- --dry-run
```

### Why `bash -c "$(curl …)"` and not `curl … | bash`

The pipe form would put the download on standard input, and standard input is where the Homebrew installer reads your password, where `gh auth login` reads your answers and where `claude-computer setup` asks its questions. With the script on stdin, all three hang or fail. The `bash -c "$(…)"` form keeps your terminal attached.

The script checks for this: a real run with no terminal on stdin prints the right form and exits 2 rather than starting something it cannot finish. `--dry-run`, `--help` and `--version` change nothing, so those do work down a pipe — `curl -fsSL https://claude-computer.com/install.sh | bash -s -- --dry-run` is fine, and it says so once.

## What it does, in order

Before it changes anything it prints a checklist — `✓` what you have, `→` what it will install, `!` what needs you — and asks once whether to go ahead. It asks you nothing else.

**Preflight.** macOS only (a Linux box exits 3: headless machines are managed from a Mac over SSH, never set up this way). macOS version and chip — the MacParakeet dictation and transcript pipeline is Apple silicon only, and the Brewfile skips it on Intel. Whether `github.com` is reachable, whether there is enough disk, and whether you are an administrator, because Homebrew needs one. Then the state of each component, what the product step would do, and the URLs it will fetch.

| Step                      | What happens                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| ------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **1. Command Line Tools** | `xcode-select --install` opens a macOS dialog — you click **Install**. The script then waits up to 30 minutes, polling until the developer directory `xcode-select -p` names actually holds a `git` and a `clang`, and those two run. It checks the directory rather than just asking `xcode-select`, because a stale developer path after an OS upgrade leaves `xcode-select -p` answering while the tools underneath are gone — and because running `/usr/bin/git` before the tools exist pops the install dialog by itself.                                                                                                                      |
| **2. Homebrew**           | Runs Homebrew's own installer, interactively, exactly as Homebrew documents it. **It asks for your password** — that is Homebrew, not this script, and it prints everything it is about to do first. Afterwards the script makes `brew` work in its own process, and appends the one `eval "$(… shellenv)"` line Homebrew asks for to `~/.zprofile` if it is not there already, telling you exactly what it appended.                                                                                                                                                                                                                               |
| **3. GitHub CLI**         | `brew install gh`. If you are not logged in, `gh auth login` runs and **you** answer it — take the defaults, GitHub.com over HTTPS, authenticate in a browser. Setup uses `gh` to make your private instance repo, so it has to be logged in; you need no SSH key yet.                                                                                                                                                                                                                                                                                                                                                                              |
| **4. Claude Code**        | `brew install --cask claude-code`, unless a Claude Code is already there. It looks for `claude` on `PATH`, the cask, and the native installer at `~/.local/bin/claude` or `~/.claude/local` — if it finds any of them it leaves them alone rather than installing a second copy.                                                                                                                                                                                                                                                                                                                                                                    |
| **5. The product**        | `brew install uv` if you have no `uv` (`claude-computer` runs on it). Then it gets the product's own installer from the release it is about to install: it reads the repository's release tags, takes the newest stable one (`--pre` lets prereleases count), and shallow-clones that tag to a temporary folder. It runs that folder's `bin/claude-computer install`, which mirrors the repository under `~/.local/share/claude-computer`, checks the release out read-only, makes it `current`, writes the wrappers, builds `~/.claude/settings.json` and adds Claude's plugin. The temporary folder is removed. Then the `~/.zshrc` block, below. |
| **6. Hand over**          | Runs `claude-computer setup`. When it finishes, tells you to open a new terminal window, start `claude` in your instance and check the status line reads **⏵⏵ auto mode on**.                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |

### The `~/.zshrc` block

The installer adds one marked block to `~/.zshrc`, and nothing else in the file:

```bash
# >>> claude-computer >>>
# Added by the claude-computer installer; it rewrites only what is between these two lines.
export CC_HOME="${CC_HOME:-$HOME/claude-computer}"
for _cc_dir in "${CC_DATA:-$HOME/.local/share/claude-computer}/bin" "$CC_HOME/bin"; do
  case ":$PATH:" in
    *":$_cc_dir:"*) ;;
    *) [ -d "$_cc_dir" ] && PATH="$_cc_dir:$PATH" ;;
  esac
done
unset _cc_dir
export PATH
# <<< claude-computer <<<
```

It puts your instance's `bin/` first and the product's `bin/` after it, once each, however many times the file is sourced, and exports `CC_HOME`. It is idempotent: a second run finds the block and, if it is as written, leaves the file byte for byte the same; if you damaged it, only the lines between the markers are rewritten. If a block has no closing line, or `~/.zshrc` is a link into your own dotfiles, the installer says so and leaves the file alone.

Setup later links the full dotfiles from the product, moving the file that is there to `~/.zshrc.backup-<date>`. [`dotfiles/zshrc`](../dotfiles/zshrc) carries the same PATH and `CC_HOME` lines, with the same "only if not already there" guard, so nothing is lost when the block goes, and a copy of that file with the block still in it adds each folder once.

## What is left for you

```bash
cd ~/claude-computer && claude
```

Log in to Claude Code. Check the status line reads **⏵⏵ auto mode on** — Shift+Tab cycles the modes, and never _bypass permissions_. Then `/setup` does the steps only you can: the sign-ins, the backup key and the macOS permissions. See [`FIRST-PROMPT.md`](FIRST-PROMPT.md).

The script does not start Claude Code for you and passes no permission-mode flag. Choosing the mode is yours.

Then `console open` starts the [console](CONSOLE.md) and opens its Home page.

## Flags

| Flag                   | What it does                                                                                                                                                                                                                                                         |
| ---------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `--dry-run`            | Print every command it would run, and the `~/.zshrc` block it would add. Changes nothing and writes nothing.                                                                                                                                                         |
| `--yes`                | Do not pause for confirmation.                                                                                                                                                                                                                                       |
| `--source <path\|url>` | Install the product from a local checkout, for development and CI, or from another repository URL, instead of `https://github.com/<template>.git`. A checkout runs its own `bin/claude-computer` and needs a release tag: give `--to`, and `--pre` for a prerelease. |
| `--to <tag>`           | Install this release (`vMAJOR.MINOR.PATCH`) instead of the newest.                                                                                                                                                                                                   |
| `--pre`                | Let prereleases count when choosing the newest.                                                                                                                                                                                                                      |
| `--no-setup`           | Install the product and stop. Run `claude-computer setup` yourself.                                                                                                                                                                                                  |
| `--help`               | The usage text.                                                                                                                                                                                                                                                      |
| `--version`            | The version, then exit.                                                                                                                                                                                                                                              |

The installer creates no repo and clones nothing, so it has no repo name and no clone folder to choose: `--name`, `--dir` and `--public-clone` stop with exit 2 and say so. Your instance's folder and its private repo are set by `claude-computer setup`.

Flags go after a `--`, because of how `bash -c` assigns arguments — the first word after the script becomes `$0`, so the flags need a placeholder in front of them:

```bash
/bin/bash -c "$(curl -fsSL https://claude-computer.com/install.sh)" -- --dry-run --no-setup
```

From a local checkout it is just `./install.sh --dry-run`.

Environment:

- `CC_INSTALL_TEMPLATE` overrides the repository slug the product comes from, for a fork:

  ```bash
  CC_INSTALL_TEMPLATE=you/your-fork /bin/bash -c "$(curl -fsSL https://claude-computer.com/install.sh)"
  ```

- `CC_DATA` moves the product (default `~/.local/share/claude-computer`; the block uses it as its default). `CC_HOME` is where your instance lives (default `~/claude-computer`).
- `NO_COLOR` turns colour off; colour is on only when the output is a terminal anyway.

> [!NOTE]
> The script also reads a set of `CC_INSTALL_TEST_*` variables. Those are for `tests/install-dry-run.sh` and `tests/install-product.sh`, which use them to simulate a machine without weakening any real check; `CC_INSTALL_TEST_ONLY_PRODUCT=1` runs only the product phase, the `~/.zshrc` block and the handover, against a throwaway `HOME`. Do not set them by hand.

## Exit codes

| Code | Meaning                                                                                                                               |
| ---- | ------------------------------------------------------------------------------------------------------------------------------------- |
| 0    | Done, or you answered no at the prompt.                                                                                               |
| 1    | A step failed, or `claude-computer setup` stopped. The message says which; re-running is safe.                                        |
| 2    | Bad arguments, a flag that is gone, or a real run with no terminal on stdin.                                                          |
| 3    | Not macOS.                                                                                                                            |
| 5    | The Command Line Tools installer did not finish within 30 minutes.                                                                    |
| 75   | The product's repository could not be reached, or has no release: try again in a minute. Nothing was changed by the step that failed. |

## The equivalent by hand

The script exists to save you these, not to hide them (`<template>` is the owner and name of this repository):

```bash
xcode-select --install
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
brew install gh uv && gh auth login
brew install --cask claude-code
git clone --depth 1 --branch <the newest release tag> https://github.com/<template>.git /tmp/cc-product
/tmp/cc-product/bin/claude-computer install
```

Then add `~/claude-computer/bin` and `~/.local/share/claude-computer/bin` to your `PATH`, in that order (the block above does it), and run `claude-computer setup`.

One difference worth knowing. The Homebrew installer finishes by printing two `eval "$(… shellenv)"` lines — **run them**, or `brew` is not on your `PATH` and the next command fails with `command not found`.

## What it never does

- **Never reads, writes or asks for a credential.** Every login is yours. There is no token, no password and no key anywhere in it.
- **Never runs `sudo` itself.** Homebrew's installer does, for its own directories, and shows you what it will do before it does it.
- **Never creates a GitHub repo or clones anything into your home.** Your instance is setup's job, and setup asks first.
- **Never replaces a file of yours.** It appends one `brew shellenv` line to `~/.zprofile` if no such line is there, and adds one marked block to `~/.zshrc`. It tells you both. `claude-computer install` builds `~/.claude/settings.json`; if you have edits of your own in that file it refuses and tells you how to adopt them (`settings-build --adopt`).
- **Never downloads anything** but the official Homebrew installer from `raw.githubusercontent.com/Homebrew/install`, the product from the repository named in the preflight, and whatever `brew` and `gh` fetch for `gh`, `uv` and the Claude Code cask. The preflight prints those URLs.
- **Never phones home.** No telemetry, no analytics, no ping.
- **Never starts Claude Code, and never sets a permission mode.**

## Troubleshooting

**The Command Line Tools dialog never appeared.** It sometimes opens behind the frontmost window — check Mission Control and the Dock. If `xcode-select --install` said "already installed" but `git --version` fails, the developer path is stale, which is common after a macOS upgrade: `sudo rm -rf /Library/Developer/CommandLineTools` and run the installer again. If the 30-minute wait times out (exit 5), the download is slow rather than stuck — let the dialog finish, then re-run the one-liner; it will see the tools and move on.

**A dialog offering to install developer tools appeared out of nowhere.** It should not, and if it does during the preflight or a `--dry-run`, that is a bug worth reporting. On a Mac without the Command Line Tools, `/usr/bin/git`, `/usr/bin/clang` and `/usr/bin/python3` are not those programs — they are one small shim that pops that dialog the moment it is _run_. So the script decides whether the tools are present by looking at the developer directory on disk, and executes `git` or `clang` only once the real binaries are there. Nothing before step 1 runs one, including the git-identity check, which is why the preflight says "checked once the Command Line Tools are in" on a fresh machine.

**`brew: command not found` after Homebrew installed.** Homebrew does not put itself on your `PATH`; the two lines it prints at the end do. The script appends one of them to `~/.zprofile`, but that only takes effect in a _new_ shell. Open a new terminal tab, or run `eval "$(/opt/homebrew/bin/brew shellenv)"` (Intel: `/usr/local/bin/brew`) in this one. This is why the script probes both prefixes by path rather than trusting `PATH`.

**`claude-computer: command not found` after the install.** The `~/.zshrc` block takes effect in a _new_ shell. Open a new terminal window, or run `exec zsh -l`. If it still fails, check that `~/.zshrc` has the block (`grep claude-computer ~/.zshrc`) and that `~/.local/share/claude-computer/bin/claude-computer` exists; `claude-computer doctor`, run by that full path, checks the rest of the wiring.

**`gh auth login` in a session with no browser** — over SSH, or in a terminal on a machine with no GUI. Choose "Login with a web browser" anyway and open the URL and code it prints on any other device; or generate a personal access token on github.com and paste it. If the script cannot get you logged in, it stops with exit 1 and everything before it stays done, so re-running picks up from there.

**"could not read the releases" (exit 75).** The script could not list the repository's release tags or fetch one: no network, GitHub having a bad minute, or a fork with no release tag (`vMAJOR.MINOR.PATCH`). Nothing was changed by that step; run it again. For a fork with only prerelease tags, add `--pre`.

**`claude-computer install stopped`.** The product's installer failed and printed why just above. Re-running is safe: it repairs the wiring and never moves to another release. A `settings:` line saying the file is not built means you have edits in `~/.claude/settings.json`; `settings-build --check` shows them and `settings-build --adopt` keeps them.

**`claude-computer setup` exited 2.** Setup needed an answer it could not ask. The product is installed either way: run `claude-computer setup` yourself in a terminal.

**You are not an administrator.** The preflight says so and Homebrew's installer will refuse. Log in as an admin user, or have one run the Homebrew step.

## For the maintainer

`https://claude-computer.com/install.sh` should be a redirect to `https://raw.githubusercontent.com/narendranag/claude-computer/main/install.sh`, not a copy. One source of truth: the file reviewed in this repo is the file people run, and a change to it ships without a second deploy. The script behaves identically fetched from either URL.

The installer fetches `bin/claude-computer` from the newest release tag, not from `main`, so the command that installs a release is the one that release shipped. It then passes `--source <url>`, so the release it installs is chosen by `claude-computer` itself: the newest stable tag, or `--to`.
