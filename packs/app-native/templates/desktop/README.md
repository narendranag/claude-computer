# __NAME__

_One sentence: what this desktop app does and who it is for._

A Tauri v2 desktop app with a React and TypeScript front end, started with `new-app desktop`.

## Run

```sh
just setup        # install dependencies
just run          # the app in development mode (the first run compiles the Rust side: a few minutes)
just test         # vitest
just lint         # Biome
just typecheck    # tsc
just build-debug  # a debug .app, unsigned
just build        # a release build: .app and .dmg
```

Needs Rust (`brew install rustup`, then `rustup default stable` once) and Xcode or its Command Line Tools (`xcode-select --install`).

## Before you give it to anyone

The identifier is `com.example.<name>` in `src-tauri/tauri.conf.json`. Change it to one you own: signing and the app's saved data are keyed to it.

## More

- `CLAUDE.md` says how the project is built and run, for a person or an agent starting here.
- `TASKS.md` has what is next; `DECISIONS.md` has what was decided and why.
- `.github/workflows/ci.yml` is one job that a change to notes or docs never starts; `.github/ci/config` says what counts as notes. `.githooks/pre-push` checks what you push before it leaves (`just setup` turns it on), and `.github/dependabot.yml` keeps the dependencies current.
