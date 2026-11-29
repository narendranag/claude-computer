# __NAME__

_One sentence: what this command-line tool does and who it is for._

A Python command-line tool, started with `new-app cli`. It uses the standard library's `argparse`, so it has no runtime dependencies, and it is managed with [uv](https://docs.astral.sh/uv/).

## Run

```sh
just setup        # install dependencies
just run --help   # run it
just test         # pytest
just lint         # ruff, pyright
just install      # put `__NAME__` on your PATH with `uv tool install`
```

## More

- `CLAUDE.md` says how the project is built and run, for a person or an agent starting here.
- `TASKS.md` has what is next; `DECISIONS.md` has what was decided and why.
- `.github/workflows/ci.yml` is fast CI: a commit that changes only notes runs only the Markdown check.
