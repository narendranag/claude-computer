# __NAME__

_One sentence: what this desktop app does and who it is for._

A Tauri v2 desktop app with a React and TypeScript front end, started with `new-app desktop`.

## Run

```sh
just setup   # install dependencies
just run     # the app in development mode
just test    # vitest
just lint
just build   # a release build with `tauri build`
```

## More

- `CLAUDE.md` says how the project is built and run, for a person or an agent starting here.
- `TASKS.md` has what is next; `DECISIONS.md` has what was decided and why.
- `.github/workflows/ci.yml` is fast CI: a commit that changes only notes runs only the Markdown check.
