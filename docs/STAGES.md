# Stages

How mature each repo is, kept as a GitHub topic by `stage` (the `app-cloudflare` pack), and what the stage decides. The stage sets how much testing a repo pays for: [`TESTING.md`](TESTING.md), [`CI.md`](CI.md).

## The five stages

| Topic              | Rank | Means                                                                                     |
| ------------------ | ---- | ----------------------------------------------------------------------------------------- |
| `stage-prototype`  | 0    | Not deployed yet. Being built.                                                            |
| `stage-internal`   | 1    | Deployed, but sign-in is limited to an allow-list, or there is no sign-in. Your own tool. |
| `stage-hobby`      | 1    | Deployed, in a personal or family brain. For you or your family.                          |
| `stage-pilot`      | 2    | Deployed with open sign-up: anyone can sign up and use it.                                |
| `stage-production` | 3    | Real users depend on it. You say so, by hand.                                             |

Internal and hobby share a rank: the tool switches between them when the rules say so.

## How a stage is worked out

`stage check` takes the repo's git toplevel and applies these rules in order. The first that answers wins.

1. **The repo already has the topic `stage-production`.** The stage is production. `stage` never adds or removes that topic.
2. **`STAGE=<name>` in `.github/ci/config`** (shell-style `KEY=value`). That stage, a pin: the repo's own word, so it can move a repo down as well as up. A production pin is reported only; the topic is still not written.
3. **Find the Worker app.** A `wrangler.jsonc`, `wrangler.json` or `wrangler.toml` at the root, in `CI_APP_DIR` from `.github/ci/config`, or one folder below the root (`node_modules` skipped). None: the stage is `n/a` (not a web app) and no topic is written.
4. **Not deployed: prototype.** Deployed means a Worker with the wrangler config's `name` is in your Cloudflare account (one list per run), or the app folder has `backups/*.sql` (written by `just deploy`, gitignored). The list is read with the store's `cloudflare.api_token` and `cloudflare.account_id` ([`SECRETS.md`](SECRETS.md)); if either is not set, or Cloudflare cannot be reached, backups alone decide, and the evidence says so.
5. **The repo is in a personal or family brain: hobby.** The nearest brain in `brains.toml` at or above the repo's folder has `kind = "personal"` or `kind = "family"` ([`CONTRACTS.md`](CONTRACTS.md)). The evidence says `kind: <kind>`.
6. **Open sign-up: pilot.** The app has `better-auth` in the `dependencies` of its `package.json` and declares open sign-up in its Worker `vars`: `SIGNUP: "open"`, or `ALLOWED_EMAILS: "*"`. Open sign-up is declared, never guessed: an app with no allow-list may still gate sign-in in code (by invitation, say). When an app opens sign-up, add `SIGNUP: "open"` in the same change.
7. **Otherwise: internal.** Deployed, sign-in limited to an allow-list, or no sign-in at all.

Every result carries evidence lines (`deployed: Worker kit on Cloudflare`, `ALLOWED_EMAILS: 3 addresses`, `kind: personal`). Email addresses are counted, never printed.

## Commands

```bash
stage check [DIR] [--json]          # computed stage, evidence, current topic, what apply would do
stage apply [DIR] [--yes]           # plan only; --yes sets the topic
stage sweep [--yes] [--json]        # every brain repo: table of repo, current, computed, action
```

`sweep` takes every brain in `brains.toml` and your instance, one row per git toplevel, skipping repos with no GitHub origin. With `--yes` it applies each row and adds one [`notify`](CONTRACTS.md) line per topic changed (`stage: <repo> <old> → <new> (<evidence>)`, not urgent).

## What apply will and will not do

- **Promote only.** If the computed rank is below the current topic's rank, nothing changes: "looks like X; not demoting". A `STAGE=` pin is the exception: it is the repo's own word, so it can demote. To lower a stage otherwise, edit the topic by hand.
- **Same rank switches.** internal and hobby replace each other.
- **`stage-production` is yours alone.** It is never added, and never removed. A repo that has it is production whatever the rules say.
- **Public repos are report-only.** `stage` never writes a topic on a public repo; you set it. Exit code 0, with the note.
- **Only repos whose origin owner is your GitHub login**, the one `gh api user` returns.
- It sets `stage-<name>` and removes the other `stage-*` topics in one `gh repo edit`; other topics are left alone.
- Tests stub `gh`, `notify` and the Cloudflare list with `STAGE_GH`, `STAGE_NOTIFY` and `STAGE_CF`; `--help` lists the variables.

## What the stage decides: mutation policy

`scripts/mutate-review.sh` reads the stage: `STAGE=` in `.github/ci/config`, else the repo's `stage-*` topic, else pilot (no topic yet).

| Stage                      | Mutation review                                                                                             |
| -------------------------- | ----------------------------------------------------------------------------------------------------------- |
| prototype, internal, hobby | off. `--anyway` runs it as advisory.                                                                        |
| pilot                      | on the core paths (`CORE_PATHS`), blocking: a surviving mutant fails. Whole-suite (static) mutants are off. |
| production                 | as pilot, plus `--full` (whole-suite mutants) before a release, from the main session, in the background.   |

A repo overrides one stage's policy with `MUTATE_AT_<STAGE>=off|advisory|core` in `.github/ci/config` (for example `MUTATE_AT_HOBBY=advisory`). `advisory` runs the review but survivors do not block. A repo with no stage topic is treated as pilot.

## Weekly sweep

Stages drift as apps are deployed and sign-up opens. Run `stage sweep --yes` weekly with the core's `schedule` tool, which defines a job for a launchd user agent (`schedule --help` has the forms). For example, Mondays at 07:00:

```bash
schedule define stage-sweep weekly:1:07:00 "stage sweep --yes"
```

The job needs `gh` signed in and, for the Worker list, the Cloudflare secrets; without the secrets the sweep still runs, judging "deployed" by `backups/*.sql`. Each topic it changes adds a line to the notify log. Remove the job with `schedule remove stage-sweep`.
