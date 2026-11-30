# Other stacks

The rules are the same; the names differ.

| Rule             | Python (pytest)                                                                                                         | Expo on jest                                 | Swift                                                                |
| ---------------- | ----------------------------------------------------------------------------------------------------------------------- | -------------------------------------------- | -------------------------------------------------------------------- |
| Many inputs      | `@pytest.mark.parametrize`                                                                                              | `test.each`                                  | parameterised `@Test(arguments:)`                                    |
| Budget           | `--junitxml` per file, counting setup and teardown (`--durations` misses teardown, where a slow fixture shutdown hides) | `--verbose` timings                          | Xcode test report                                                    |
| Clock            | `time-machine`                                                                                                          | `jest.useFakeTimers()` (fake `Date` only)    | inject a `Clock`                                                     |
| Counts as a skip | `skip`, `skipif`, `xfail`, `pytest.skip()`                                                                              | `xit`, `xdescribe`, `test.skip`, `test.todo` | `XCTSkip`, `.disabled`, a skip in the scheme (check the scheme file) |
| `.only`          | none                                                                                                                    | `fit`, `test.only` (forbidden)               | none                                                                 |
| Mutation         | mutmut: `pyproject.toml`, select by function glob, `# pragma: no mutate`                                                | StrykerJS (jest runner)                      | none yet                                                             |
| Retries          | pytest retries nothing by default: keep it so                                                                           | `retryTimes` stays 0                         | none                                                                 |

A skip counts as a changed test: it needs the `Test-change:` trailer like any other weakening.

## Python

- Unit and integration are markers or folders in one pytest run, not separate projects. Integration uses a real temporary SQLite file.
- Patching an environment variable or a path (`monkeypatch.setenv`, `tmp_path`) is fine. Patching the project's own collaborators is not: pass a fake instead.
- No timing assertions. Count the work instead: `sqlite3`'s `set_trace_callback` counts statements, which stay flat as the data grows.
- Inject `sleep` and shorten poll intervals. An HTTP test server whose `shutdown()` waits out `serve_forever`'s 0.5 s poll can cost tens of seconds across a suite: set `poll_interval=0.01`.
- The read-only guard for a shared seed is `PRAGMA query_only=ON`. Build test data with factory functions, not raw-SQL fixtures.
- A budget plugin must count setup and teardown as well as the call.

## Expo

The app-native scaffold runs its tests on vitest, so the vitest rules apply as they are. The column above is for a project on jest (`jest-expo`): `xit`, `fit`, `xdescribe` and `test.todo` count under the weakening rules. Everything else is as for vitest: literal expected values, `test.each`, mocks only at the network edge. The mobile client uses the same response schemas as the web app.

## Swift

XCTest or Swift Testing. `XCTSkip` and `.disabled` count as skips, and a skip made in the scheme is a change to the scheme file, so it needs the trailer too. Inject the clock instead of calling `Date()` in code under test.
