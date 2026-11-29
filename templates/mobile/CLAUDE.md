# __NAME__

<!-- /new-app replaces this stub. Keep it short: what, for whom, how to run it. -->

**What:** _one sentence_
**For:** _me / family / public_
**Target:** mobile

## Context

- Your instance (`$CC_HOME`) holds your machines, secrets and decisions. How every project is built: `docs/DEV-GUIDELINES.md` in the claude-computer product. Deviations are listed below with the reason.
- Tasks: `TASKS.md` in this folder. Decisions: `DECISIONS.md`.

## Stack

Expo (React Native, TypeScript) + Expo Router + NativeWind.

Deviations from DEV-GUIDELINES: _none_

## Run

`just setup` · `just run` · `just test` · `just lint`

## Deploy

EAS Build + EAS Submit.

Secrets come from your instance's sops store: `secrets exec --only NAME,… -- <cmd>` locally (or `.envrc` + direnv with `secrets env`), and into deploy targets with the platform's secret command. Never committed, never in a `.env`.

## Analytics and errors

None yet. When this project needs a hosted service, keep its key in the secrets store (`secrets set <name>.<field>`, which a person runs) and name it in `.envrc`; never in a file.
