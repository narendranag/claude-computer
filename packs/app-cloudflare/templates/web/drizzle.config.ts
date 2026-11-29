import { defineConfig } from "drizzle-kit";

// Migrations are generated from the schema (`pnpm db:generate`), never written by hand and never
// pushed: wrangler applies the SQL in drizzle/ (wrangler.jsonc, migrations_dir).
export default defineConfig({
  dialect: "sqlite",
  schema: "./src/worker/db/schema.ts",
  out: "./drizzle",
});
