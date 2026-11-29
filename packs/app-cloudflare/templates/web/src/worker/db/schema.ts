import { integer, sqliteTable, text } from "drizzle-orm/sqlite-core";

// An example table. Change it, then `just migrate` writes the SQL in drizzle/. Never edit a migration
// that has been applied.
export const notes = sqliteTable("notes", {
  id: integer("id").primaryKey({ autoIncrement: true }),
  body: text("body").notNull(),
  createdAt: integer("created_at", { mode: "timestamp" })
    .notNull()
    .$defaultFn(() => new Date()),
});
