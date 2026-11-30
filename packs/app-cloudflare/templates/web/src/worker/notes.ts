// The example `notes` table's reads. Replace with the app's own; the tests in test/integration/ show how to cover them.
import { desc, isNull } from "drizzle-orm";
import { getDb } from "./db";
import { notes } from "./db/schema";
import type { Env } from "./env";

/** Notes that are not deleted, newest first (the later id first when two share a second), at most `limit`. */
export async function listNotes(env: Pick<Env, "DB">, limit = 50) {
  return getDb(env)
    .select()
    .from(notes)
    .where(isNull(notes.deletedAt))
    .orderBy(desc(notes.createdAt), desc(notes.id))
    .limit(limit);
}
