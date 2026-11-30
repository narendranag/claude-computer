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
