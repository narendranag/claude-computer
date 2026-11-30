# Principles

Nine rules the product is built on. Each page says what the rule means, why it exists and how a tool or a file in this repo carries it out. They are in the order you meet them: how work is done, how it is kept safe, how it is kept.

| Principle                                                               | In one line                                                                                            |
| ----------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------ |
| [Scripts over prose](scripts-over-prose.md)                             | A deterministic step is a tool with a `--help` and an exit code, not a paragraph Claude follows.       |
| [The map is a contract](the-map-is-a-contract.md)                       | Each Mac has a record of what it has and runs, and `map-check` fails when the two drift.               |
| [Questions don't stop the work](questions-dont-stop-the-work.md)        | Claude asks with a proposed default and carries on; you end each question one of four ways.            |
| [One committer per repo](one-committer-per-repo.md)                     | In a shared repo one session commits; the others edit and tell it.                                     |
| [Nothing is lost between sessions](nothing-is-lost-between-sessions.md) | Tasks, a Resume line, `/bye` and a restore after compaction carry the next step into the next session. |
| [Ask by consequence](ask-by-consequence.md)                             | Destructive actions, credentials, money and publishing always ask; the rest does not.                  |
| [Fast CI](fast-ci.md)                                                   | CI runs only what a commit can affect, and a deploy waits for green on that exact commit.              |
| [Files over databases](files-over-databases.md)                         | Six plain files, each with one writer, a version, a reader that never crashes and a test.              |
| [Packs, not features](packs-not-features.md)                            | The core is the first hour; everything else is opt-in and removable.                                   |

Back to the [README](../../README.md).
