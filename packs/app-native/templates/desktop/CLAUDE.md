# __NAME__

<!-- /new-app replaces this stub. Keep it short: what, for whom, how to run it. -->

**What:** _one sentence_
**For:** _me / family / public_
**Target:** desktop

## Context

- Your instance (`$CC_HOME`) holds your machines, secrets and decisions. How every project is built: `docs/DEV-GUIDELINES.md` in the claude-computer product. Deviations are listed below with the reason.
- Tasks: `TASKS.md` in this folder. Decisions: `DECISIONS.md`.

## Stack

Tauri v2 with a React + TypeScript front end (Vite), from `create-tauri-app`'s `react-ts` template. No hand-written Rust unless unavoidable: reach for a Tauri plugin first. Biome for lint and format, vitest for tests, pnpm. Needs Rust (`rustup`) and Xcode's Command Line Tools.

The Rust side lives in `src-tauri/`: `tauri.conf.json` (product name, identifier, window), `Cargo.toml`, `capabilities/` (what the front end may call: add a permission there when a plugin needs one) and `src/lib.rs`. `src-tauri/Cargo.lock` appears on the first build: commit it. `src-tauri/target/` is git-ignored.

`tauri.conf.json` ships with `"csp": null`, which turns the content security policy off: set one before you release.

Deviations from DEV-GUIDELINES: _none_

## Run

`just setup` · `just run` · `just test` · `just lint` · `just typecheck` · `just build-debug` · `just build`

## Deploy

`just build` makes the `.app` and the `.dmg` in `src-tauri/target/release/bundle/`, unsigned. The identifier (`com.example.<name>` in `tauri.conf.json`) is a placeholder: set your own. Signing with a Developer ID certificate and notarizing, so that other people's Macs open it without a warning, needs a paid Apple Developer account and is yours to do, not an agent's; the scaffold has no release workflow.

Secrets come from your instance's sops store: `secrets exec --only NAME,… -- <cmd>` locally (or `.envrc` + direnv with `secrets env`), and into deploy targets with the platform's secret command. Never committed, never in a `.env`.

## Analytics and errors

None yet. When this project needs a hosted service, keep its key in the secrets store (`secrets set <name>.<field>`, which a person runs) and name it in `.envrc`; never in a file.
