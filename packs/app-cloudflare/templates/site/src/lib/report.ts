// Error reporting to any Sentry-compatible tracker (crashyard, Sentry, GlitchTip, ...), with no SDK: one
// POST of a Sentry envelope. It is off until the SENTRY_DSN secret is set, and it sends only the
// error, its stack and the release: nothing about the visitor or the request.

export interface Dsn {
  endpoint: string;
  key: string;
}

/** https://<key>@<host>/<project> becomes the tracker's envelope address; anything else is null. */
export function parseDsn(dsn: string | undefined): Dsn | null {
  if (!dsn) return null;
  try {
    const u = new URL(dsn);
    const project = u.pathname.split("/").filter(Boolean).pop();
    if (!u.username || !project || !u.protocol.startsWith("http")) return null;
    return { endpoint: `${u.protocol}//${u.host}/api/${project}/envelope/`, key: u.username };
  } catch {
    return null;
  }
}

export function envelope(error: unknown, release: string | undefined): string {
  const e = error instanceof Error ? error : new Error(String(error));
  const eventId = crypto.randomUUID().replaceAll("-", "");
  const event = {
    event_id: eventId,
    timestamp: Date.now() / 1000,
    platform: "javascript",
    level: "error",
    release,
    exception: {
      values: [{ type: e.name, value: e.message, stacktrace: { frames: stackFrames(e) } }],
    },
  };
  const header = { event_id: eventId, sent_at: new Date().toISOString() };
  return [JSON.stringify(header), JSON.stringify({ type: "event" }), JSON.stringify(event)].join(
    "\n",
  );
}

function stackFrames(e: Error): { function: string }[] {
  return (e.stack ?? "")
    .split("\n")
    .slice(1)
    .map((line) => ({ function: line.trim() }))
    .reverse();
}

/** Report an error; a failure to report is swallowed, so reporting never breaks the page. */
export async function report(
  error: unknown,
  env: { SENTRY_DSN?: string; GIT_SHA?: string },
): Promise<void> {
  const dsn = parseDsn(env.SENTRY_DSN);
  if (!dsn) return;
  try {
    await fetch(dsn.endpoint, {
      method: "POST",
      headers: {
        "content-type": "application/x-sentry-envelope",
        "x-sentry-auth": `Sentry sentry_version=7, sentry_key=${dsn.key}, sentry_client=claude-computer/1`,
      },
      body: envelope(error, env.GIT_SHA || undefined),
    });
  } catch {
    // The tracker is down; the page must not be.
  }
}
