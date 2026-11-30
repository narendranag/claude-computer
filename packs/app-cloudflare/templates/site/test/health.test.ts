import { describe, expect, it } from "vitest";
import { health, REQUIRED_BINDINGS, REQUIRED_SECRETS } from "../src/lib/health";
import { envelope, parseDsn } from "../src/lib/report";

describe("health", () => {
  it("is ok, 200, when nothing is required", () => {
    expect(REQUIRED_BINDINGS).toEqual([]);
    expect(REQUIRED_SECRETS).toEqual([]);
    expect(health({ GIT_SHA: "abc" })).toEqual({
      status: 200,
      body: { ok: true, version: "abc", missing: [] },
    });
  });

  it("names what is missing and answers 503", () => {
    const { status, body } = health({ KV: {} }, { bindings: ["KV", "DB"], secrets: ["API_KEY"] });
    expect(status).toBe(503);
    expect(body.missing).toEqual(["DB", "API_KEY"]);
  });
});

describe("error reporting", () => {
  it("is off without a usable DSN", () => {
    expect(parseDsn(undefined)).toBeNull();
    expect(parseDsn("")).toBeNull();
    expect(parseDsn("not a dsn")).toBeNull();
    expect(parseDsn("https://tracker.example/1")).toBeNull();
  });

  it("turns a DSN into the tracker's envelope address", () => {
    expect(parseDsn("https://key123@tracker.example/42")).toEqual({
      endpoint: "https://tracker.example/api/42/envelope/",
      key: "key123",
    });
  });

  it("sends the error and the release, and nothing else", () => {
    const lines = envelope(new Error("boom"), "abc").split("\n");
    expect(lines).toHaveLength(3);
    const event = JSON.parse(lines[2]);
    expect(event.release).toBe("abc");
    expect(event.exception.values[0].value).toBe("boom");
    expect(Object.keys(event).sort()).toEqual(
      ["event_id", "exception", "level", "platform", "release", "timestamp"].sort(),
    );
  });
});

describe("health, when a deploy skipped the E2E suite", () => {
  it("says so, so anyone reading /health can see it", () => {
    expect(health({ E2E_STATUS: "skipped" })).toStrictEqual({
      status: 200,
      body: { ok: true, version: "dev", missing: [], e2e: "skipped" },
    });
  });

  it.each([["passed"], [""], ["Skipped"]])(
    "says nothing about it when E2E_STATUS is %j",
    (value) => {
      expect(health({ E2E_STATUS: value })).toStrictEqual({
        status: 200,
        body: { ok: true, version: "dev", missing: [] },
      });
    },
  );
});
