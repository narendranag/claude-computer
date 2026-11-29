import { drizzle } from "drizzle-orm/d1";
import type { Env } from "../env";

// In a server function, take the bindings from `import { env } from "cloudflare:workers"`.
export const getDb = (env: Pick<Env, "DB">) => drizzle(env.DB);
