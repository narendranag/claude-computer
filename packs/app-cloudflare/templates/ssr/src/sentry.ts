import type { Env } from "./env";

// Error reporting to any Sentry-compatible tracker (crashyard, Sentry, GlitchTip, ...). It is off until
// the SENTRY_DSN secret is set. Nothing about the person or the request is collected: every
// dataCollection category is off, so a report has the error, its stack and the release only.
export function sentryOptions(env: Pick<Env, "SENTRY_DSN" | "GIT_SHA">) {
  return {
    dsn: env.SENTRY_DSN || undefined,
    release: env.GIT_SHA || undefined,
    dataCollection: {
      userInfo: false,
      cookies: false,
      httpHeaders: false,
      httpBodies: [],
      urlQueryParams: false,
      databaseQueryData: false,
      stackFrameVariables: false,
    },
  };
}
