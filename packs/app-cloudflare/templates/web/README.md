# __NAME__

_One sentence: what this web app does and who it is for._

A React app and its API on one Cloudflare Worker, started with `new-app web` (the app-cloudflare pack): Vite, React, TanStack Router, Hono, and a D1 database through Drizzle.

## Run

```sh
just setup     # install the packages and browsers; apply the migrations to the local D1
just run       # the app in workerd with a local D1, on http://localhost:5173
just test      # the unit and integration tests, and each file's time against its budget
just e2e       # Playwright, in Chromium and WebKit
just lint      # Biome, the type checks, the docs
just migrate   # after a schema change
just deploy    # refuses unless CI is green on this commit; runs the full E2E suite first
```

## More

- `CLAUDE.md` says how the project is built, run and shipped, and what to do before the first deploy.
- `TASKS.md` has what is next; `DECISIONS.md` has what was decided and why.
- `.github/workflows/ci.yml` is one job that a change to notes or docs never starts; `.github/ci/config` says what counts as notes. `.githooks/pre-push` checks what you push before it leaves (`just setup` turns it on), and `.github/dependabot.yml` keeps the dependencies current.
