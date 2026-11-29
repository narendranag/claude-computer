# __NAME__

_One sentence: what this web app does and who it is for._

A Next.js web app, started with `new-app web`. It runs on Cloudflare Workers through OpenNext.

## Run

```sh
just setup     # install dependencies
just run       # the dev server on http://localhost:3000
just test      # vitest
just e2e       # Playwright, in its own Chromium
just lint
just preview   # the production build under Cloudflare's runtime, locally
just deploy    # refuses unless CI is green on this commit
```

## More

- `CLAUDE.md` says how the project is built and run, for a person or an agent starting here.
- `TASKS.md` has what is next; `DECISIONS.md` has what was decided and why.
- `.github/workflows/ci.yml` is fast CI: a commit that changes only notes runs only the Markdown check.
