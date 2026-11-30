import * as Sentry from "@sentry/cloudflare";
import { Hono } from "hono";
import { HTTPException } from "hono/http-exception";
import type { Env } from "./env";
import { health } from "./health";
import { listNotes } from "./notes";
import { sentryOptions } from "./sentry";

const app = new Hono<{ Bindings: Env }>();

app.get("/api/health", async (c) => {
  const { status, body } = await health(c.env);
  return c.json(body, status);
});

app.get("/api/notes", async (c) => c.json(await listNotes(c.env)));

app.onError((err, c) => {
  if (err instanceof HTTPException) return err.getResponse();
  console.error(err);
  Sentry.captureException(err);
  return c.json({ error: "internal" }, 500);
});

export default Sentry.withSentry((env: Env) => sentryOptions(env), { fetch: app.fetch });
