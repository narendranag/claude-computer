import { describe, expect, it } from "vitest";
import { copyrightLine } from "../src/lib/copyright";

const in2026 = () => new Date("2026-06-15T12:00:00Z");

describe("copyrightLine", () => {
  it("names the first year alone in that year", () => {
    expect(copyrightLine("Acme", 2026, in2026)).toBe("© 2026 Acme");
  });

  it.each([
    ["a year later", 2025, "© 2025–2026 Acme"],
    ["five years later", 2021, "© 2021–2026 Acme"],
    ["a first year still ahead", 2027, "© 2026 Acme"],
  ])("counts %s", (_when, since, expected) => {
    expect(copyrightLine("Acme", since, in2026)).toBe(expected);
  });

  it("leaves out the owner when it is empty", () => {
    expect(copyrightLine("", 2026, in2026)).toBe("© 2026");
  });

  it("takes the year from the clock it is given on New Year's Eve", () => {
    expect(copyrightLine("Acme", 2025, () => new Date(2025, 11, 31, 23, 59))).toBe("© 2025 Acme");
  });
});
