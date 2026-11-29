import * as Sentry from "@sentry/cloudflare";
import handler from "@tanstack/react-start/server-entry";
import type { Env } from "./env";
import { health } from "./health";
import { sentryOptions } from "./sentry";

// The Worker's entry (wrangler.jsonc, main). /api/health is answered here, before the app, so it
// works whatever state the app's routes are in; everything else is TanStack Start's.
export default Sentry.withSentry((env: Env) => sentryOptions(env), {
  async fetch(request: Request, env: Env) {
    if (new URL(request.url).pathname === "/api/health") {
      const { status, body } = await health(env);
      return Response.json(body, { status });
    }
    return handler.fetch(request);
  },
});
