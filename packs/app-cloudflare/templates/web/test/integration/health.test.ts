// The health check against a real D1 (the unit tests in test/health.test.ts give it a fake that answers or fails).
import { describe, expect, it } from "vitest";
import { health } from "../../src/worker/health";
import { localEnv } from "../support";

describe("health on a real local database", () => {
  it("is ok, 200, with the database answering", async () => {
    const { env } = await localEnv({ migrate: true });
    const { status, body } = await health({ ...env, GIT_SHA: "abc1234" });
    expect(status).toBe(200);
    expect(body).toStrictEqual({ ok: true, version: "abc1234", missing: [], db: "ok" });
  });
});
