import type { D1Database } from "@cloudflare/workers-types";
import type { MailBinding } from "./mail";

// What the Worker is given: bindings from wrangler.jsonc, secrets from `wrangler secret put`.
export interface Env {
  DB: D1Database;
  /** Secret. A Sentry-compatible DSN; with none set, nothing is reported. */
  SENTRY_DSN?: string;
  /** Optional: the `send_email` binding. See mail.ts; off until it is in wrangler.jsonc. */
  EMAIL?: MailBinding;
  /** Optional var: the From address for mail.ts. */
  MAIL_FROM?: string;
  /** Set by `just deploy` (--var GIT_SHA:<commit>): the commit that is running. */
  GIT_SHA?: string;
  /** Set by `just deploy` (--var E2E_STATUS:<result>): `skipped` when the full E2E suite was skipped. */
  E2E_STATUS?: string;
}
