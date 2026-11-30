import { integer, sqliteTable, text } from "drizzle-orm/sqlite-core";

// An example table. Change it, then `just migrate` writes the SQL in drizzle/. Never edit a migration
// that has been applied. A record with history is soft-deleted (a deleted_at column), never cascaded away.
export const notes = sqliteTable("notes", {
  id: integer("id").primaryKey({ autoIncrement: true }),
  body: text("body").notNull(),
  createdAt: integer("created_at", { mode: "timestamp" })
    .notNull()
    .$defaultFn(() => new Date()),
  deletedAt: integer("deleted_at", { mode: "timestamp" }),
});
