# Contracts

Everything you look at in claude-computer is a view over files that tools write. There is no database. Seven of those files are contracts: each has one writer, a version, a reader in `lib/contracts.py` that never crashes on bad input, and a test with fixtures (`tests/contracts.sh`). The console and the method read these files and the commands that write them, and nothing else. A pack that adds a channel or a check reads and writes them the same way.

| File                     | Where                     | Written by                                           | Read by                                         |
| ------------------------ | ------------------------- | ---------------------------------------------------- | ----------------------------------------------- |
| `brains.toml`            | your instance (`CC_HOME`) | `brains add` and `brains remove`, or you by hand     | `brains list`, `tasks list`, the console        |
| `TASKS.md`               | each brain's folder       | that brain's session                                 | `tasks list`, `tasks check`, the console        |
| `.dashboard/state.json`  | each brain's folder       | `dashboard`, and `questions` for the question fields | `dashboard check`, `questions`, the console     |
| `summary/<name>.json`    | `$CC_STATE`               | the job that owns it, through `write_summary`        | the console                                     |
| `machines/<host>.md`     | your instance (`CC_HOME`) | this Mac's session                                   | `map-check`, `doctor`                           |
| `notify.jsonl`           | `$CC_STATE`               | `notify`, and only it                                | `notify tail`, the console's Feed               |
| `.activity/events.jsonl` | each brain's folder       | `activity`, and `dashboard` for its own changes      | `activity events`, `activity plan`, the console |

`$CC_STATE` is per-Mac state that never goes in git: `$CC_STATE` if set, else `$XDG_STATE_HOME/claude-computer`, else `~/.local/state/claude-computer`.

## How readers behave

A reader returns the data it could use and a status. It never raises on bad input.

| Status    | Meaning                                                                                                |
| --------- | ------------------------------------------------------------------------------------------------------ |
| `ok`      | Read, and valid.                                                                                       |
| `missing` | There is no such file.                                                                                 |
| `stale`   | Valid, but older than its own `fresh_for` (summaries only). The data is still returned.                |
| `broken`  | Unparseable or invalid. `reason` says why; `data` holds whatever rows were usable.                     |
| `newer`   | A version this release does not know. `data` is empty, so nothing is shown that might be read wrongly. |

Three rules follow from this:

- **"Not checked" is never a pass.** A missing summary is shown as missing. It is never shown as zero.
- **The registry is the only list.** `brains suggest` scans for folders that have a `CLAUDE.md` and prints the ones that are not registered. It never adds them.
- **Unknown keys are ignored.** A reader takes the fields it knows and leaves the rest, so a newer writer's extra field does not break an older reader.

## Versioning

Each contract carries its version, and a version never changes shape. Any change to what a field means, or to which fields are required, is a new version. A reader that meets a version higher than it knows reports `newer` instead of guessing. Adding an optional field to the current version is allowed only when a reader that ignores it still reads the file correctly.

| File                     | Where the version is                  | Current     |
| ------------------------ | ------------------------------------- | ----------- |
| `brains.toml`            | optional top-level `schema = N`       | 1 (default) |
| `TASKS.md`               | none: the format is the markers below | -           |
| `.dashboard/state.json`  | `"version": N`                        | 1           |
| `summary/<name>.json`    | `"schema": "summary/N"`               | `summary/1` |
| `machines/<host>.md`     | optional front matter `schema: N`     | 1 (default) |
| `notify.jsonl`           | `"v": N` on every line                | 1           |
| `.activity/events.jsonl` | none: the format is the fields below  | -           |

## `packs.toml` and `PACK.toml` are configuration, not contracts

Two more files are read the same careful way but are not among the seven: `packs.toml` (your instance's list of packs that are on) and each pack's `PACK.toml` (what the pack is and needs). Neither is shown in the console or written by a job. `lib/contracts.py` has `read_pack_manifest(path)` for `PACK.toml` because several tools need the same answer; it returns the same statuses (`ok`, `missing`, `broken`, `newer`), keeps the parts of a broken manifest it could read, and ignores unknown keys. The format is in `docs/PACKS.md`.

## `brains.toml`

The one registry of your brains: every folder that has its own `CLAUDE.md` and `TASKS.md`. One `[[brain]]` table each.

```toml
[[brain]]
name = "website"          # a unique slug: letters, digits, '.', '_', '-'
path = "~/projects/website" # absolute, or starting with ~
kind = "project"          # free text; the default is "project"
note = "the public site"  # optional
health = "https://example.com/api/health" # optional: where the deployed app reports its health; `ci-check` reads it

[brain.links]             # optional: names and URLs the console shows
docs = "https://example.com/docs"
```

The instance itself is always the brain `claude-computer`, at `CC_HOME`. It is never listed, and a brain cannot take that name. The reader marks the file `broken` for a duplicate name or path, a relative path, a name that is not a slug or a `health` that is not an `http` or `https` address; the entries before the fault are still returned. `brains add` and `brains remove` edit the file as text, so your comments and layout stay, and they refuse to write a file that cannot be read back.

## `TASKS.md`

Four sections, in any order: `## Now`, `## Next`, `## Later`, `## Done` (case does not matter).

```markdown
## Now

- [ ] write the release notes 📅 2026-12-01 #docs
      An indented line belongs to the task above.

## Done

- [x] cut the branch ✅ 2026-11-28
```

- A task starts at the left edge with `- [ ]` (open) or `- [x]` (done), then a space.
- `📅 YYYY-MM-DD` is the due date and `✅ YYYY-MM-DD` the date it was finished. `#tag` words are tags.
- Indented lines after a task belong to it.
- Other headings, prose, comments (`<!-- -->`) and code fences are kept and not listed. Tasks under an unknown `##` heading are read but not listed.

The reader keeps every line it does not understand, in place. `tasks_render(tasks_parse(text)) == text` byte for byte, and the parse result carries `sha256`, the hash of the raw text, so an editor can refuse to save over a file that changed under it. `tasks check` reports what the parser found: a bad checkbox (`- [] x`, `- [y] x`, `- [ ]x`), a bad date, an unknown section, a task before any section. Those are problems inside a readable file, so the status stays `ok`.

## `.dashboard/state.json`, version 1

Written by `dashboard`. Version 1 is frozen: any change is version 2.

```text
{
  "version": 1,
  "title": "…", "goal": "…",
  "created": "ISO time", "updated": "ISO time",
  "tasks":        [{"id", "title", "status", "note"?, "since"}],
  "questions":    [{"id", "text", "default"?, "default_state"?, "answer"?, "since", "resolution"?, "answered_at"?, "answered_via"?, "acked_at"?}],
  "deliverables": [{"id", "label", "href", "note"?, "since"}],
  "blockers":     [{"id", "text", "since"}]
}
```

- `id` is letters, digits, `.`, `_` or `-` (at most 64) and is unique within its list.
- A task's `status` is `pending`, `in_progress`, `done`, `blocked` or `cancelled`.
- A question's `default_state` is `proposed`, `applied` or `hold`.
- A question may also carry `resolution` (`answered`, `accepted`, `parked` or `dropped`), `answered_at` (ISO time), `answered_via` (free text such as `chat` or `console`) and `acked_at` (ISO time). A question is open when it has no `answer` and its `resolution` is absent or `parked`.
- Every time is ISO 8601.

`questions` is the second writer, and it writes only the question fields `resolution`, `answer`, `answered_at`, `answered_via` and `acked_at`, through `write_dashboard_state`: it reads the whole file, changes those fields on the questions it means and writes the document back atomically, so no other key is lost. A question whose `default_state` is `applied` belongs to the session that asked it, and `questions` never lists or changes it.

`dashboard check` validates a file against this shape: exit 0 if valid, exit 1 with the reasons if it is invalid or `newer`.

## `summary/<name>.json`

A job's one-line state for the console: counts, never message bodies. The file is named after the job (`<name>` is a slug) and has one writer, the job that owns it, through `write_summary(name, counts, errors, fresh_for, href=None)`, which writes a temp file and renames it.

```json
{
  "schema": "summary/1",
  "name": "mail",
  "generated": "2026-12-01T09:00:00+00:00",
  "fresh_for": 3600,
  "counts": { "unread": 3, "waiting": 0 },
  "errors": ["token expired"],
  "href": "https://example.com/mail"
}
```

`fresh_for` is a number of seconds. Once `generated` is older than that, the reader returns `stale` with the data still attached, and the console shows how old it is. `href` is optional. A name that does not match the file, a `counts` value that is not a whole number or a `generated` that is not a time makes the file `broken`.

A summary that needs one row per item names each count `<what>.<item>` and keeps every value a whole number. The fleet pack's `summary/fleet.json` does this for each machine: `reachable.<host>` (1 yes, 0 no, -1 not checked), `probed.<host>` (epoch seconds, 0 never), `drift.<host>` (-1 not checked) and `notchecked.<host>`, plus the totals `hosts`, `reachable`, `unreachable`, `unchecked` and `drift`. A host's name is letters, digits, `-` and `_`, so the item never contains a dot.

## `machines/<host>.md`

The record of one Mac: front matter, then prose and sections whose heading ends in `(checked)`. The front matter is `key: value` lines between `---` lines; a value in square brackets is a list; `host` is required. Under each `## <heading> (checked)` heading, every bullet whose text starts with a backticked token records that token, and `map-check` diffs those against the machine. Everything else in the file is prose and is never parsed.

The reader returns `{frontmatter, checked}`, where `checked` maps each heading to its tokens. Without front matter or without `host` the status is `broken`.

## `notify.jsonl`

One JSON object per line, written by `notify` before any channel is tried, so the Feed is complete even when delivery fails. The channels are the banner and each pack's `[notify] channel` (`docs/PACKS.md`).

```json
{
  "v": 1,
  "at": "2026-12-01T09:00:00+00:00",
  "host": "mac1",
  "from": "backup",
  "brain": "website",
  "text": "…",
  "urgent": true,
  "href": null
}
```

`append_notify` appends one line, then trims the file to its last 2,000 lines (write a temp file, then rename). The reader skips a line that is not JSON or not valid and counts it in `reason`; the status is then `broken` and the good lines are still returned.

## `.activity/events.jsonl`

A brain's log of what its session and subagents did: one JSON object per line, oldest first, append-only. A brain commits it. It is written by `activity` (`now`, `log`, `agent start`, `agent end`) and, for each real change, by `dashboard task`, `question`, `deliverable` and `blocker`, which append the same line. Both go through `append_activity`, one `os.write` per line, so two writers never interleave. A write that fails fails `activity` (exit 1) and only warns in `dashboard`.

```json
{
  "ts": "2026-12-01T09:00:00+05:30",
  "kind": "step",
  "actor": "main",
  "text": "Schema: 12 tests",
  "phase": "A",
  "milestone": "M1",
  "link": "docs/schema.md",
  "status": "ok",
  "model": "sonnet",
  "role": "implementer"
}
```

- `ts` and `kind` are required text. `ts` is the writer's local time, ISO 8601 with its offset, to the second. Every other field is optional and left out when empty.
- `kind` is `now` (what the main session is doing), `step`, `decision`, `review`, `commit`, `question`, `milestone`, `note`, `agent-start` or `agent-end`. A reader shows a kind it does not know rather than dropping it.
- `actor` is who did it: `main` for the session, or a subagent's id. `agent-start` carries `model` (any short name) and `role`, and `agent-end` with the same `actor` closes it, with `status` `ok` or `fail`.
- `status` is `ok` or `fail`. `link` is a URL, or a path relative to the brain's folder. `phase` and `milestone` are free text.

There is no version marker: the format is the fields above, and the only change allowed is an optional field that a reader which ignores it still reads correctly. `read_activity` skips a blank line and a line that is not an object with a `ts` and a `kind` (a half-written last line), counts them in `reason`, and returns the rest; `activity events --json` prints that list. No log is an empty list.

`activity plan --json` is the brain's `TASKS.md` as columns, for the console's plan view. It never fails: a problem is listed in `errors`.

```json
{
  "kind": "tasks",
  "columns": [
    {
      "name": "Now",
      "items": [
        { "text": "Build the thing", "status": "open", "due": "2026-12-05" }
      ]
    },
    { "name": "Next", "items": [] },
    { "name": "Later", "items": [] }
  ],
  "counts": { "now": 1, "next": 0, "later": 0, "done": 4 },
  "errors": [
    "TASKS.md:7: bad checkbox: use `- [ ]` or `- [x]` followed by a space"
  ]
}
```

`kind` is `tasks`, or `none` when the brain has no `TASKS.md` (then `columns` is empty and every count 0). An item's `status` is `open` or `done` (ticked, and still in its section); `due` is `YYYY-MM-DD` or `null`. `counts.now`, `next` and `later` count open tasks, and `done` counts the Done section plus the ticked tasks left in the other three. The Resume line is not an item. A line with a `v` higher than 1 is skipped and the status is `newer`.
