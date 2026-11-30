// A shared-seed file (docs/TESTING.md, "The real thing" 4): one localEnv call, in beforeAll, one seed, and every test
// reads through readOnly(env), which throws on any statement that is not SELECT or WITH. The seed here is two rows; use
// the pattern when a file's tests all read the same large dataset. This file also tests readOnly itself (test/support.ts).
import { beforeAll, describe, expect, it } from "vitest";
import type { Env } from "../../src/worker/env";
import { listNotes } from "../../src/worker/notes";
import { makeNote } from "../builders";
import { localEnv, readOnly } from "../support";

let env: Env;
beforeAll(async () => {
  const e = await localEnv({ migrate: true });
  await makeNote(e.env, { body: "first note", createdAt: new Date("2026-11-01T00:00:00Z") });
  await makeNote(e.env, { body: "second note", createdAt: new Date("2026-11-02T00:00:00Z") });
  env = readOnly(e.env);
});

describe("a shared seed, read through readOnly", () => {
  it("lists the seeded notes, newest first", async () => {
    expect((await listNotes(env)).map((n) => n.body)).toEqual(["second note", "first note"]);
  });

  it("counts the seeded notes", async () => {
    const row = await env.DB.prepare("SELECT count(*) AS n FROM notes").first<{ n: number }>();
    expect(row).toEqual({ n: 2 });
  });
});

describe("readOnly", () => {
  it("lets a WITH read the seeded rows", async () => {
    const row = await env.DB.prepare(
      "WITH n AS (SELECT body FROM notes) SELECT count(*) AS c FROM n",
    ).first<{
      c: number;
    }>();
    expect(row).toEqual({ c: 2 });
  });

  it("lets a SELECT through whatever comments and whitespace come first", async () => {
    const row = await env.DB.prepare(
      "  -- the note\n /* by hand */ select body from notes where id = 1",
    ).first<{
      body: string;
    }>();
    expect(row).toEqual({ body: "first note" });
  });

  it("lets a batch of SELECTs run", async () => {
    const [a, b] = await env.DB.batch([
      env.DB.prepare("SELECT count(*) AS n FROM notes"),
      env.DB.prepare("SELECT count(*) AS n FROM notes WHERE deleted_at IS NOT NULL"),
    ]);
    expect([a.results[0], b.results[0]]).toEqual([{ n: 2 }, { n: 0 }]);
  });

  it.each([
    ["an INSERT", "INSERT INTO notes (body) VALUES ('x')"],
    ["an UPDATE", "UPDATE notes SET body = 'x'"],
    ["a DELETE", "DELETE FROM notes"],
    ["a DROP", "DROP TABLE notes"],
    ["a PRAGMA", "PRAGMA defer_foreign_keys = true"],
    ["a DELETE behind a line comment", "-- select\nDELETE FROM notes"],
    ["a DELETE behind a block comment", "/* select */ DELETE FROM notes"],
  ])("throws on %s through prepare", (_what, sql) => {
    expect(() => env.DB.prepare(sql)).toThrow(/not SELECT or WITH/);
  });

  it("throws on a write through exec", () => {
    expect(() => env.DB.exec("DELETE FROM notes")).toThrow(/not SELECT or WITH/);
  });

  it("throws on a write through a session", () => {
    expect(() => env.DB.withSession("first-unconstrained").prepare("DELETE FROM notes")).toThrow(
      /not SELECT or WITH/,
    );
  });

  it("lets a session read", async () => {
    const row = await env.DB.withSession("first-unconstrained")
      .prepare("SELECT count(*) AS n FROM notes")
      .first<{ n: number }>();
    expect(row).toEqual({ n: 2 });
  });
});
