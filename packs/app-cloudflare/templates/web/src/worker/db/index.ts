import { drizzle } from "drizzle-orm/d1";
import type { Env } from "../env";

export const getDb = (env: Pick<Env, "DB">) => drizzle(env.DB);
