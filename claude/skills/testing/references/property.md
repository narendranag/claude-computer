# Property tests

## Where they pay

Parsers, serialisers, round trips (`parse(format(x)) == x`), and pure algorithms with an invariant. Not CRUD, and never against a database.

A property test is exempt from the literal-value rule; its examples are not.

## fast-check (TypeScript)

- `retry: 0` on the test. A random seed can fail once and pass on retry, and the failure is never seen.
- On failure, print the seed and path (`fc.assert(prop, { seed, path })`) so it reproduces.
- Commit each counterexample as a literal case: `examples: [[…]]` in `fc.assert`, or its own `test`.

## Hypothesis (Python)

- A CI profile with `deadline=None`, since the default 200 ms deadline is a wall-clock threshold, and `derandomize=True`.
- Keep found examples with `@example(...)`.
