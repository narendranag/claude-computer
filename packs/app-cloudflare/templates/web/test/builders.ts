// Builders (docs/TESTING.md, "The real thing", rule 3): each test owns its data and makes it here, not with hand-written
// SQL. Each takes overrides for just the fields the test is about, fills the rest with something valid, inserts the
// row through the same schema the app uses, and returns it. This template has no sign-in, so there is no account.
import { getDb } from "../src/worker/db";
import { notes } from "../src/worker/db/schema";
import type { Env } from "../src/worker/env";

export type Note = typeof notes.$inferSelect;

/** A note. The body is made up; `createdAt` and `deletedAt` are the fields tests are usually about. */
export async function makeNote(
  env: Pick<Env, "DB">,
  overrides: Partial<typeof notes.$inferInsert> = {},
): Promise<Note> {
  const [row] = await getDb(env)
    .insert(notes)
    .values({ body: "A made-up note", ...overrides })
    .returning();
  return row;
}
