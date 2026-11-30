// A unit test: pure logic, no bindings, so it runs in the `unit` project (vitest.config.ts).
import { describe, expect, it } from "vitest";
import { ageLabel } from "../src/worker/age";

const NOW = () => new Date("2026-12-01T12:00:00Z");
const ago = (ms: number) => new Date(NOW().getTime() - ms);
const MINUTE = 60_000;

describe("ageLabel", () => {
  it("says just now for a note made this second", () => {
    expect(ageLabel(NOW(), NOW)).toBe("just now");
  });

  it.each([
    ["59 seconds", 59_000, "just now"],
    ["1 minute", MINUTE, "1 minute ago"],
    ["59 minutes", 59 * MINUTE, "59 minutes ago"],
    ["1 hour", 60 * MINUTE, "1 hour ago"],
    ["23 hours", 23 * 60 * MINUTE, "23 hours ago"],
    ["24 hours", 24 * 60 * MINUTE, "1 day ago"],
    ["a week", 7 * 24 * 60 * MINUTE, "7 days ago"],
  ])("labels %s as %s", (_age, ms, expected) => {
    expect(ageLabel(ago(ms), NOW)).toBe(expected);
  });

  it("says just now for a date in the future, when the clocks disagree", () => {
    expect(ageLabel(new Date("2026-12-01T12:05:00Z"), NOW)).toBe("just now");
  });

  it("answers an empty string for an invalid date", () => {
    expect(ageLabel(new Date(""), NOW)).toBe("");
  });
});
