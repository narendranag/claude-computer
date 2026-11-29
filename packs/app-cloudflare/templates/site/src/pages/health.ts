import { env } from "cloudflare:workers";
import type { APIRoute } from "astro";
import { health } from "../lib/health";
import { report } from "../lib/report";

// Runs in the Worker (the pages themselves are static files).
export const prerender = false;

export const GET: APIRoute = async () => {
  try {
    const { status, body } = health(env);
    return Response.json(body, { status });
  } catch (err) {
    await report(err, env as { SENTRY_DSN?: string; GIT_SHA?: string });
    return Response.json({ ok: false, error: "internal" }, { status: 500 });
  }
};
