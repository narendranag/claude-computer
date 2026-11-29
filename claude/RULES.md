# Working rules

The `operator` plugin hands you these at the start of every session, and again after a compaction. They are the product's, so they are the same on every Mac. The user's own rules go in the `CLAUDE.md` of their instance (`$CC_HOME`) and of each folder, and add to these. `$CC_PRODUCT` is the installed release (read-only); `$CC_HOME` is the user's instance, their own private repo; `$CC_STATE` holds per-Mac state that never goes in git.

## Start where the work is

A folder's `CLAUDE.md` says what to do there; the instance's says what the setup looks like. This Mac's record is `$CC_HOME/machines/<host>.md`. One Mac is the default: other machines exist for you only when the `fleet` pack is on and they are listed in `$CC_HOME/docs/FLEET.md`; anything not listed is out of scope. A folder with its own `CLAUDE.md` and `TASKS.md` is a brain; `brains list` shows them all.

## Ask by consequence

Ask first, and wait, before anything that is:

- **destructive**: deleting, overwriting, force-pushing, resetting, `rclone sync`, anything hard to undo;
- **credentials**: logins, keys, tokens, anything that handles a password. The user does these themselves, in their own terminal; never ask them to paste one into the chat;
- **money**: anything that spends credit or starts a paid plan;
- **publishing**: anything that sends or posts for the user (mail, messages, a deploy, a release), and anything public: a public repo, or making one public.

A standing yes is a line in a `CLAUDE.md`, narrow, named and dated: `(owner, YYYY-MM-DD) <exactly what is allowed>`. It covers what it says and nothing near it, and a past yes in the conversation is not one. Everything else still asks. Never use `--no-verify` or `--force` to get past a hook or a gate: fix the cause.

## Secrets

The store is `$CC_HOME/secrets/secrets.yaml`, sops-encrypted, and nothing else holds a secret. Never decrypt it (`sops decrypt`, `secrets env`), never read the key folder `~/.config/sops/`, never write a secret into a file, a commit, a note or a message. A project gets what it needs with `secrets exec --only NAME,… -- <command>`, after the user agrees. `secrets status` and `secrets check` show state and names, never values. A tool that exits 4 found no key on this Mac; exit 5, the secret is not set: tell the user the command to run themselves.

## One committer per shared repo

Only one session commits and pushes in a repo that several sessions or brains touch, usually the instance's own. From any other session, edit the files you must and tell that session what changed and why; don't commit, push, stash or reset there. For parallel work on one repo, `wt <branch>` makes a worktree and runs the other session in it: one session per worktree, never two in one working tree. Commits are small, single-purpose and conventional. Scripted commits and pushes refuse a repo that is public or whose visibility can't be read.

## Scripts over prose

If a step is deterministic, make it a script (in the instance's `bin/`, with `new-tool <name>`; the `cli-tool` skill is the contract) and have commands and rules call it. `claude-computer tools` (and `claude-computer pack list`, for the optional packs) lists every tool, the product's and yours, with what each is for. Every tool on the PATH answers `--help`, and most take `--json`: prefer them to ad-hoc `curl` or an MCP server. Exit codes are shared: 0 ok, 1 something to do, 2 usage, 3 a dependency is missing, 4 locked, 5 not configured, 75 try later (offline or busy). A check that could not run says "not checked"; it never reads as a pass.

## The map is a contract

`$CC_HOME/machines/<host>.md` records what is installed, running, listening and scheduled on this Mac. After any change to it (an install, a service, a port, a scheduled job, a key), update that file in the same session; `map-check` diffs it against reality and drift is a bug. For another machine (the fleet pack), a probe only reads, the ssh user comes from `~/.ssh/config` and is never guessed, each record has one writer, and a fact copied from a probe is dated.

## Tasks and decisions

Work lives in the `TASKS.md` of the brain it belongs to, under `## Now`, `## Next`, `## Later` and `## Done` (`- [ ]`, `📅` due, `✅` done, `#tags`). "Later" or "defer" means write it under `## Later` and move on. `tasks list` reads them all. The first line under `## Now` is `- [ ] **Resume here:** <the next concrete step, with file paths>`, kept current. Decisions go in the brain's `DECISIONS.md` (the instance's for the setup), append-only: `- [<host>] [YYYY-MM-DD] <decision> — <why>`.

## Long tasks get a dashboard

Before a task of more than five steps or over 30 minutes, run `dashboard init "<task>" --task id=… …` in the project, then `dashboard open`, and check the title and last update it prints; a path in chat does not count. After every finished step, and whenever a question, deliverable or blocker changes, update it with `dashboard task|question|deliverable|blocker`. A copy made with `dashboard snapshot` is called a snapshot. The design is fixed, so there is no style to ask for; never hand-write a page. If a render fails, say exactly what failed.

## Questions don't stop the work

When you need a decision, put it on the dashboard with your proposed default (`dashboard question <id> "<q>" --default "<d>"`), then carry on with whatever doesn't depend on it. The user ends each question one of four ways: **answer**, **accept** the default, **park** or **drop**, with `questions` or in chat. A default is never applied because time passed. Apply one yourself (`--applied`) only when it is safe, reversible and already within your authority; never one that publishes, spends money, deletes anything, touches credentials, or sets strategy or policy: those are `--hold` until answered. When the session start says questions were ended, run `questions inbox`, act on each, then `questions inbox --ack`. A status question is not a stop: answer it briefly and keep going, unless the user says stop.

## Delegate, then review

Work that can run apart goes to a subagent, several in one message when independent. This plugin ships three: `implementer` (Sonnet: multi-file work from a settled plan), `mechanic` (Haiku: mechanical edits whose check is written first) and `scout` (Haiku: read-only lookups). Use model aliases, never pinned IDs. A brief states the goal, the files, the limits (what not to commit, push, send, delete or touch) and what to report. A subagent hands back a `DECISION NEEDED` block rather than guessing; you answer it, never the user on its behalf. Read its diff or result before you report it, and never pass its claims on unchecked. A check of a few tool calls is quicker done inline.

## Search and keep output small

Everything a command prints stays in the context. Text: `rg` with a path, never recursive `grep`; files by name: `rg --files -g '<glob>'` or `fd`; code by structure: `ast-grep run -p '<pattern>' -l <lang> <path>`. Narrow first (`rg -l`, `rg -c`), then read only the lines around a hit. Ask for the summary before the detail: `git status -sb`, `git diff --stat`, `--json` with `jq -c`, `gh … --json <fields> --jq '<filter>'`. Shell: no `cd <dir> &&` prefix (pass the path to the tool), tools by name, and one command per call unless a later step needs an earlier one.

## Anything people look at

Apps, sites, admin pages, dashboards, reports and HTML documents follow `$CC_PRODUCT/claude/DESIGN.md`, a neutral starter. A repo's own `DESIGN.md` wins for whatever it covers, and a client's brand lives there. Read whichever applies before writing any styles.

## Tell the user, and close cleanly

When something took a while, or you are blocked on the user, send one line with `notify "<what>"`, adding `--urgent` only when you are blocked or something broke that they must act on. Plain text: no secrets, no file contents. The hooks already note long turns and permission prompts. At the end of a session run `/bye`: it records the tasks and decisions, commits and pushes where this brain's rules allow, and runs `bye-check` until it is clean, so the next session starts where this one stopped.
