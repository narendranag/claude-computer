---
name: d1
description: Build and run an app's database on Cloudflare D1 with the app-cloudflare pack — create it, change the schema with Drizzle, migrate before the deploy without breaking the running code, back up and restore, and when a SQLite file or something else fits better. Use whenever a task touches a database, a schema, a migration, `wrangler d1`, Drizzle, a D1 backup or restore, or "where should this data live", even if the word D1 is not used.
---

# D1, the app database on Workers

SQLite everywhere, one dialect through Drizzle. On Workers that is D1, one database per app. This skill follows the `web` and `ssr` scaffolds' `justfile` and `wrangler`; it never replaces them. The app itself is the `cloudflare-app` skill's.

## Create it (the person's step)

```sh
pnpm exec wrangler d1 create <name> --location <region>
```

Pick the region nearest the users. It prints a `database_id`: paste it into `wrangler.jsonc` under `d1_databases` (binding `DB`, `migrations_dir: "drizzle"`). The scaffold ships an all-zero placeholder and `just deploy` refuses while it is there.

## Change the schema

1. Edit the schema (`src/worker/db/schema.ts` in `web`, `src/db/schema.ts` in `ssr`).
2. `just migrate`: `drizzle-kit generate` writes `drizzle/NNNN_*.sql`, then wrangler applies it to the local D1.
3. `just test` (the integration project applies every migration to a throwaway local D1); commit the SQL with the schema change.
4. `just deploy`.

Migrations are generated, never pushed and never edited once applied.

## Deploy order, and why migrations come first

`just deploy` builds, runs `wrangler d1 migrations apply DB --remote`, then deploys the code. So for a moment the old code runs against the new schema. Make every migration work with the code that is live now: **expand, then contract**.

- Add columns (nullable, or with a default), tables and indexes first. Deploy.
- Stop using the old column in code. Deploy.
- Drop it in a later deploy.

A migration that drops or rewrites data asks the person first, even when deploys are otherwise on green. Never run `migrations apply --remote` by hand outside `just deploy` without their OK.

## Backups and restore

- Time Travel is built in: `wrangler d1 time-travel info <db>` and `restore`. A restore overwrites production: ask first.
- Before a risky change: `wrangler d1 export <db> --remote --output backups/<name>.sql` (`backups/` is git-ignored). Restore from an export with `wrangler d1 execute <db> --remote --file <file>`; that overwrites data too, so ask.
- For a database that matters, run an export on a schedule and keep it somewhere that is not Cloudflare (the storage pack's archive is one place). An export with no check is not a backup: look at its size and read it back.

## Tests

Before you write or change a test, load the `testing` skill.

Test the functions that use the database on a real local D1, not a mock: the `web` and `ssr` scaffolds have `localEnv()` in `test/support.ts` (one miniflare per worker, every `drizzle/*.sql` migration applied, emptied on each call), builders in `test/builders.ts`, and `readOnly(env)` for a file that seeds once and shares the rows. Such tests live in `test/integration/`. The rules, and how to choose between a shared seed and a writes file, are in [references/d1-fixtures.md](references/d1-fixtures.md). A narrow fake of the interface (the scaffold's unit test of the health check) is fine for a pure function that only calls `prepare().first()`. Migrations are tested by `localEnv()` itself: it applies every one, in order, before the first test.

## Rules

- No fallback when the database is missing: fail loudly. The health route reports `db`: `ok`, `missing` or `error`, and answers 503 unless it is `ok`.
- Soft-delete records with history (a `deleted_at` column) rather than cascading them away.
- No FTS5 or other virtual tables: D1's export cannot back them up.
- Workers KV is a cache, never the app database.

## When something else fits

| Data                                                   | Use                                                           |
| ------------------------------------------------------ | ------------------------------------------------------------- |
| A local tool, CLI or desktop app                       | a SQLite file in WAL mode, backed up before every bulk change |
| Small data people or agents edit (a few thousand rows) | files in git (Markdown or YAML with a schema)                 |
| Analysis over datasets                                 | DuckDB over Parquet or CSV                                    |
| Past D1's 10 GB, or data per tenant                    | split D1, or a Durable Object on SQLite per tenant            |
| Reached from outside Cloudflare                        | the app's own Worker API                                      |
| Outgrown SQLite                                        | Postgres, and only then                                       |
