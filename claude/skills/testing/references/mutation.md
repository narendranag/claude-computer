# Mutation review

Coverage says a line ran. Mutation testing says whether a test would notice the line changing: delete a filter and a covered line can break no test at all.

## When

- Before merging a change that touches the project's core paths (auth, scope, keys, payments). A project lists them in one place (the app templates use `CORE_PATHS` in `.github/ci/config`), so a script decides, not judgement.
- By hand, on any logic you doubt.
- Never on a schedule, and never on every push: on a suite with real bindings it takes minutes per file.

## How

If the project has `mutate-review`, run it. It builds line ranges from `git diff -U0`, mutates only those lines, and prints one line per survivor: `file:line mutator original → replacement`, with the tests that cover it, and lists uncovered code separately. If it does not, do the same by hand:

- StrykerJS with the vitest runner: `--mutate 'src/x.ts:12-40'` for each changed range, `--incremental`, and `concurrency` set to what the machine can carry (each worker is a test runner process, plus a bindings runtime if the suite has one);
- under pnpm, `"plugins": ["@stryker-mutator/vitest-runner"]` is needed, and `ignorePatterns` for stray links or generated folders.

**Run it isolated.** Stryker's per-test coverage loses mutants when vitest shares modules across files (`isolate: false`), so it can report mutants as uncovered that an isolated run kills. Use a vitest config of its own for mutation (`vitest.mutate.config.ts`, the normal config with `isolate: true`) and treat an unexpected NoCoverage as a fault in the run, not a gap in the tests.

Fix a slow fixture first: Stryker reruns the covering tests once per mutant, so fixture start-up dominates.

**Stop every fixture an isolated file starts.** Isolated, a module that caches one miniflare per worker (`shared ??= …`) starts one per test file instead, and nothing stops it: Stryker's runner lives for the whole run, so they pile up (one run reached 556 `workerd` and crashed a 16 GB Mac). The scaffolds export `disposeShared()` from `test/support.ts` and call it in an `afterAll` in `test/setup.ts` when `TEST_ISOLATED` is set; `vitest.mutate.config.ts` sets it, with `maxWorkers: 2`. A vitest project that is `isolate: true` in normal runs needs `env: { TEST_ISOLATED: "1" }` too.

**When it runs.** The repo's stage decides (`docs/STAGES.md`): off at prototype, internal and hobby; blocking on the core paths at pilot and production; `--full` (whole-suite, static mutants) before a production release; `--anyway` runs an off stage as advisory.

**Who runs it.** The main session, once, in the background, waiting for it to exit. Never a subagent or a workflow step, never two at once, never under `timeout`, never killed and started again. `mutate-review` holds a per-machine lock, sets concurrency from memory, refuses to start among orphaned `workerd`, and stops its own process group however it ends; a run that looks stuck is a decision to hand back, not to retry.

## Reading survivors

Read each survivor; never score them. Each ends one of two ways:

1. **A new test, derived from the spec.** Ask "what should this code do here?", never "what does it do now?". A test that pins current behaviour also pins its bugs.
2. **An equivalent mutant** (no test could tell the difference, for example a cache that only affects speed): `// Stryker disable next-line <mutator>: <reason>`. Only the main session approves a disable, never the agent that wrote the code.

## Python

mutmut 3 needs a `pyproject.toml` with a `[tool.mutmut]` section:

- `also_copy` must include `tests/`, since a `conftest.py` alone fails;
- set pytest's `testpaths` and `norecursedirs`, or a bare `pytest` collects the `mutants/` folder.

It selects mutants by function-name glob, not by line (`mutmut run "mypkg.parser.x_parse_date*"`), so map the changed lines to their functions. Mark an equivalent mutant `# pragma: no mutate`. Mutants in functions whose tests live in other files show as survivors: include those test files. That `pyproject.toml` becomes pytest's config, so a change to it is a test-config change.
