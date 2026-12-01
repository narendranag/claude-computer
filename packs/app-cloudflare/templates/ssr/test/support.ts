// A real local D1 (miniflare, through wrangler's platform proxy), migrated from drizzle/*.sql.
// No mocks: the same SQL that runs in production runs here, in a throwaway in-memory copy.
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import type {
  D1Database,
  D1PreparedStatement,
  D1SessionBookmark,
  D1SessionConstraint,
} from "@cloudflare/workers-types";
import { getPlatformProxy } from "wrangler";
import type { Env } from "../src/env";

type Proxy = Awaited<ReturnType<typeof getPlatformProxy<Env>>>;

async function migrateAll(db: D1Database) {
  const dir = join(process.cwd(), "drizzle");
  for (const f of readdirSync(dir)
    .filter((n) => n.endsWith(".sql"))
    .sort()) {
    const statements = readFileSync(join(dir, f), "utf8").split("--> statement-breakpoint");
    for (const s of statements) if (s.trim()) await db.prepare(s).run();
  }
}

// One miniflare and one migrated D1 per vitest worker (vitest.config.ts runs with isolate: false), not one per
// call: starting miniflare is most of a test's time. Each localEnv call empties it again, so a test still gets a
// database with nothing in it. A call with migrate: false (the unmigrated states) still gets a throwaway of its own.
let shared: Promise<Proxy> | undefined;

/** Stops the shared miniflare. Under isolate: true (vitest.mutate.config.ts) every test file loads this module afresh
 * and starts its own, so test/setup.ts calls this after each file; without it Stryker's runner keeps them all, and a
 * mutation run once started hundreds of workerd and took a 16 GB Mac down. */
export async function disposeShared() {
  const p = shared;
  shared = undefined;
  if (p) await (await p).dispose();
}

/** Deletes every row of every table. Bind an R2 bucket and empty it here too (list, then delete, page by page). */
async function emptied(proxy: Proxy) {
  const { DB } = proxy.env;
  const { results } = await DB.prepare(
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT GLOB 'sqlite_*' AND name NOT GLOB '_cf_*'",
  ).all<{ name: string }>();
  await DB.batch([
    DB.prepare("PRAGMA defer_foreign_keys = true"),
    ...results.map((t) => DB.prepare(`DELETE FROM "${t.name}"`)),
  ]);
}

export async function localEnv(opts: { migrate: boolean }) {
  let proxy: Proxy;
  if (opts.migrate) {
    shared ??= (async () => {
      const p = await getPlatformProxy<Env>({ persist: false });
      await migrateAll(p.env.DB);
      return p;
    })();
    proxy = await shared;
    await emptied(proxy);
  } else {
    proxy = await getPlatformProxy<Env>({ persist: false });
  }
  const env = { ...proxy.env } as Env;
  return { env, dispose: opts.migrate ? async () => {} : () => proxy.dispose() };
}

type DbLike = Pick<D1Database, "prepare" | "batch">;

// A SQL comment or whitespace in front of the first keyword must not hide a write.
const LEADING = /^(?:\s+|--[^\n]*(?:\n|$)|\/\*[\s\S]*?\*\/)*/;

function guard(sql: string) {
  if (!/^(?:select|with)\b/i.test(sql.replace(LEADING, "")))
    throw new Error(
      `readOnly: a read-only test ran a statement that is not SELECT or WITH: ${sql.slice(0, 80)}`,
    );
}

function readOnlyDb<T extends DbLike>(db: T): T {
  const wrapped = {
    prepare: (sql: string) => {
      guard(sql);
      return db.prepare(sql);
    },
    // Every statement in a batch came through prepare above; the batch only runs them.
    batch: (stmts: D1PreparedStatement[]) => db.batch(stmts),
  };
  return wrapped as unknown as T;
}

/**
 * `env` with a database that throws on any statement that is not SELECT or WITH (docs/TESTING.md, "The real thing",
 * rule 4): the guard for a file that seeds once in `beforeAll` and shares the rows between its tests. Wraps `prepare`,
 * `exec`, `batch` and the session `withSession` hands out. A test that writes goes in a file of its own.
 */
export function readOnly(env: Env): Env {
  const db = env.DB;
  const guarded = readOnlyDb(db);
  const wrapped = {
    ...guarded,
    exec: (sql: string) => {
      guard(sql);
      return db.exec(sql);
    },
    withSession: (constraint?: D1SessionBookmark | D1SessionConstraint) => {
      const session = db.withSession(constraint);
      return { ...readOnlyDb(session), getBookmark: () => session.getBookmark() };
    },
  };
  return { ...env, DB: wrapped as unknown as D1Database };
}
