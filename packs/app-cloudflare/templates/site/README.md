# __NAME__

_One sentence: what this site is and who it is for._

A site on Cloudflare Workers, started with `new-app site` (the app-cloudflare pack): Astro builds the pages to static files, and the few routes that run code (`/health`) run in the Worker.

## Run

```sh
just setup     # install the packages and browsers
just run       # the site in workerd, on http://localhost:4321
just test      # the unit tests, and each file's time against its budget
just e2e       # Playwright, in Chromium and WebKit
just lint      # Biome and the docs
just deploy    # refuses unless CI is green on this commit; runs the full E2E suite first
```

## More

- `CLAUDE.md` says how the project is built, run and shipped, and what to do before the first deploy.
- `TASKS.md` has what is next; `DECISIONS.md` has what was decided and why.
- `.github/workflows/ci.yml` is one job that a change to notes or docs never starts; `.github/ci/config` says what counts as notes. `.githooks/pre-push` checks what you push before it leaves (`just setup` turns it on), and `.github/dependabot.yml` keeps the dependencies current.
