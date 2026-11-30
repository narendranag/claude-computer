// A "writes" file: each test calls localEnv for an empty database and makes the rows it needs with builders. A test that
// writes, or needs an empty or unusual database, stays in a file like this one (docs/TESTING.md, "The real thing" 4).
import { describe, expect, it } from "vitest";
import { listNotes } from "../../src/worker/notes";
import { makeNote } from "../builders";
import { localEnv } from "../support";

describe("listNotes", () => {
  it("answers an empty list on an empty database", async () => {
    const { env } = await localEnv({ migrate: true });
    expect(await listNotes(env)).toEqual([]);
  });

  it("lists the newest note first", async () => {
    const { env } = await localEnv({ migrate: true });
    await makeNote(env, { body: "older", createdAt: new Date("2026-11-01T00:00:00Z") });
    await makeNote(env, { body: "newer", createdAt: new Date("2026-11-02T00:00:00Z") });
    expect((await listNotes(env)).map((n) => n.body)).toEqual(["newer", "older"]);
  });

  it("puts the later note first when two share a second", async () => {
    const { env } = await localEnv({ migrate: true });
    const at = new Date("2026-11-01T00:00:00Z");
    await makeNote(env, { body: "first", createdAt: at });
    await makeNote(env, { body: "second", createdAt: at });
    expect((await listNotes(env)).map((n) => n.body)).toEqual(["second", "first"]);
  });

  it("leaves out a deleted note", async () => {
    const { env } = await localEnv({ migrate: true });
    await makeNote(env, { body: "kept" });
    await makeNote(env, { body: "gone", deletedAt: new Date("2026-11-03T00:00:00Z") });
    expect((await listNotes(env)).map((n) => n.body)).toEqual(["kept"]);
  });

  it.each([
    ["no limit given", undefined, 50],
    ["a limit of 2", 2, 2],
    ["a limit of 0", 0, 0],
  ])("returns at most the limit: %s", async (_what, limit, expected) => {
    const { env } = await localEnv({ migrate: true });
    for (let i = 0; i < 60; i++) await makeNote(env, { body: `note ${i}` });
    expect(await listNotes(env, limit)).toHaveLength(expected);
  });
});
