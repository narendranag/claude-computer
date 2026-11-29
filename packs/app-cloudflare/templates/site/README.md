# __NAME__

_One sentence: what this site is and who it is for._

A site on Cloudflare Workers, started with `new-app site` (the app-cloudflare pack): Astro builds the pages to static files, and the few routes that run code (`/health`) run in the Worker.

## Run

```sh
just setup     # install the packages
just run       # the site in workerd, on http://localhost:4321
just test      # vitest
just e2e       # Playwright, in its own Chromium
just lint      # Biome and the docs
just deploy    # refuses unless CI is green on this commit
```

## More

- `CLAUDE.md` says how the project is built, run and shipped, and what to do before the first deploy.
- `TASKS.md` has what is next; `DECISIONS.md` has what was decided and why.
- `.github/workflows/ci.yml` is fast CI: a commit that changes only notes runs only the Markdown check.
