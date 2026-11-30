// GET /api/health: is this deploy able to work? It names what is missing (names only, never a value)
// and answers 503 while anything required is missing, so `just smoke` and any uptime check see it.

/** Bindings the app cannot run without (wrangler.jsonc). Add yours here. */
export const REQUIRED_BINDINGS: readonly string[] = ["DB"];
/** Secrets the app cannot run without (`wrangler secret put NAME`). Add yours here, e.g. "SESSION_SECRET". */
export const REQUIRED_SECRETS: readonly string[] = [];

// The smallest part of D1 the check uses, so tests need no Cloudflare types.
interface DbLike {
  prepare(sql: string): { first(): Promise<unknown> };
}

export interface Health {
  ok: boolean;
  version: string;
  missing: string[];
  db: "ok" | "missing" | "error";
  /** Present only when the deploy skipped the full E2E suite (`just deploy --skip-e2e`); `ci-check` reports it. */
  e2e?: "skipped";
}

export async function health(
  bindings: object,
  required = { bindings: REQUIRED_BINDINGS, secrets: REQUIRED_SECRETS },
): Promise<{ status: 200 | 503; body: Health }> {
  const env = bindings as Record<string, unknown>;
  const missing = [
    ...required.bindings.filter((name) => !env[name]),
    ...required.secrets.filter((name) => typeof env[name] !== "string" || env[name] === ""),
  ];
  let db: Health["db"] = "missing";
  if (env.DB) {
    try {
      await (env.DB as DbLike).prepare("select 1 as ok").first();
      db = "ok";
    } catch {
      db = "error";
    }
  }
  const ok = missing.length === 0 && db === "ok";
  const version = typeof env.GIT_SHA === "string" && env.GIT_SHA ? env.GIT_SHA : "dev";
  const body: Health = { ok, version, missing, db };
  if (env.E2E_STATUS === "skipped") body.e2e = "skipped";
  return { status: ok ? 200 : 503, body };
}
