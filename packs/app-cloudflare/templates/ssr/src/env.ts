import type { D1Database } from "@cloudflare/workers-types";

// What the Worker is given: bindings from wrangler.jsonc, secrets from `wrangler secret put`.
export interface Env {
  DB: D1Database;
  /** Secret. A Sentry-compatible DSN; with none set, nothing is reported. */
  SENTRY_DSN?: string;
  /** Set by `just deploy` (--var GIT_SHA:<commit>): the commit that is running. */
  GIT_SHA?: string;
}
