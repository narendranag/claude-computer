import { describe, expect, it } from "vitest";
import { health, REQUIRED_BINDINGS } from "../src/worker/health";
import { sentryOptions } from "../src/worker/sentry";

const db = (works: boolean) => ({
  prepare: () => ({
    first: async () => {
      if (!works) throw new Error("database is down");
      return { ok: 1 };
    },
  }),
});

describe("health", () => {
  it("requires the database and says so", () => {
    expect(REQUIRED_BINDINGS).toContain("DB");
  });

  it("names the binding that is missing and answers 503", async () => {
    const { status, body } = await health({});
    expect(status).toBe(503);
    expect(body).toMatchObject({ ok: false, missing: ["DB"], db: "missing" });
  });

  it("is ok, 200, with the database", async () => {
    const { status, body } = await health({ DB: db(true), GIT_SHA: "abc123" });
    expect(status).toBe(200);
    expect(body).toEqual({ ok: true, version: "abc123", missing: [], db: "ok" });
  });

  it("is not ok when the database errors", async () => {
    const { status, body } = await health({ DB: db(false) });
    expect(status).toBe(503);
    expect(body.db).toBe("error");
  });

  it("names a required secret that is unset or empty, never its value", async () => {
    const required = { bindings: ["DB"], secrets: ["SESSION_SECRET", "API_KEY"] };
    const { body } = await health({ DB: db(true), API_KEY: "" }, required);
    expect(body.missing).toEqual(["SESSION_SECRET", "API_KEY"]);
    expect(JSON.stringify(body)).not.toContain("hunter2");
  });
});

describe("error reporting", () => {
  it("is off without SENTRY_DSN", () => {
    expect(sentryOptions({}).dsn).toBeUndefined();
  });

  it("is on with one, and collects nothing about the request", () => {
    const o = sentryOptions({ SENTRY_DSN: "https://key@tracker.example/1", GIT_SHA: "abc" });
    expect(o.dsn).toBe("https://key@tracker.example/1");
    expect(o.release).toBe("abc");
    expect(o.dataCollection.cookies).toBe(false);
    expect(o.dataCollection.httpBodies).toEqual([]);
  });
});

describe("health, when a deploy skipped the E2E suite", () => {
  it("says so, so anyone reading /api/health can see it", async () => {
    const { status, body } = await health({ DB: db(true), E2E_STATUS: "skipped" });
    expect(status).toBe(200);
    expect(body).toStrictEqual({ ok: true, version: "dev", missing: [], db: "ok", e2e: "skipped" });
  });

  it.each([["passed"], [""], ["Skipped"]])(
    "says nothing about it when E2E_STATUS is %j",
    async (value) => {
      const { body } = await health({ DB: db(true), E2E_STATUS: value });
      expect(body).toStrictEqual({ ok: true, version: "dev", missing: [], db: "ok" });
    },
  );
});

// What the route must say about secrets and the version, from the spec in health.ts: a required secret is missing
// unless it is a non-empty string; the app is ok only when nothing is missing and the database answers; the version is
// the deploy's GIT_SHA when that is a non-empty string, otherwise "dev".
describe("health, required secrets", () => {
  const required = { bindings: ["DB"], secrets: ["SESSION_SECRET", "API_KEY"] };

  it("names only the secrets that are not set", async () => {
    const { body } = await health({ DB: db(true), SESSION_SECRET: "hunter2" }, required);
    expect(body.missing).toEqual(["API_KEY"]);
  });

  it("is ok, 200, with nothing missing once every secret is set", async () => {
    const { status, body } = await health(
      { DB: db(true), SESSION_SECRET: "hunter2", API_KEY: "k-123" },
      required,
    );
    expect(status).toBe(200);
    expect(body).toStrictEqual({ ok: true, version: "dev", missing: [], db: "ok" });
  });

  it("answers 503 while a secret is missing, even with the database answering", async () => {
    const { status, body } = await health({ DB: db(true), SESSION_SECRET: "hunter2" }, required);
    expect(status).toBe(503);
    expect(body).toStrictEqual({ ok: false, version: "dev", missing: ["API_KEY"], db: "ok" });
  });

  it("treats a secret that is not a string as missing", async () => {
    const { body } = await health(
      { DB: db(true), SESSION_SECRET: "hunter2", API_KEY: 42 },
      required,
    );
    expect(body.missing).toEqual(["API_KEY"]);
  });
});

describe("health, the version", () => {
  it.each([
    ["absent", undefined, "dev"],
    ["empty", "", "dev"],
    ["not a string", 123, "dev"],
    ["a sha", "abc123", "abc123"],
  ])("is the GIT_SHA when it is a non-empty string, else dev: %s", async (_case, sha, version) => {
    const { body } = await health({ DB: db(true), GIT_SHA: sha });
    expect(body.version).toBe(version);
  });
});
