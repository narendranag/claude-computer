// GET /health: is this deploy able to work? It names what is missing (names only, never a value) and
// answers 503 while anything required is missing, so `just smoke` and any uptime check see it.

/** Bindings the site cannot run without (wrangler.jsonc). Add yours here. */
export const REQUIRED_BINDINGS: readonly string[] = [];
/** Secrets the site cannot run without (`wrangler secret put NAME`). Add yours here. */
export const REQUIRED_SECRETS: readonly string[] = [];

export interface Health {
  ok: boolean;
  version: string;
  missing: string[];
  /** Present only when the deploy skipped the full E2E suite (`just deploy --skip-e2e`); `ci-check` reports it. */
  e2e?: "skipped";
}

export function health(
  bindings: object,
  required = { bindings: REQUIRED_BINDINGS, secrets: REQUIRED_SECRETS },
): { status: 200 | 503; body: Health } {
  const env = bindings as Record<string, unknown>;
  const missing = [
    ...required.bindings.filter((name) => !env[name]),
    ...required.secrets.filter((name) => typeof env[name] !== "string" || env[name] === ""),
  ];
  const ok = missing.length === 0;
  const version = typeof env.GIT_SHA === "string" && env.GIT_SHA ? env.GIT_SHA : "dev";
  const body: Health = { ok, version, missing };
  if (env.E2E_STATUS === "skipped") body.e2e = "skipped";
  return { status: ok ? 200 : 503, body };
}
