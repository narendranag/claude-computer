import { afterEach, describe, expect, it, vi } from "vitest";
import { copyrightLine } from "../src/lib/copyright";

// Without a clock argument the footer takes today's year from the system clock. The clock is faked here, so the
// expected years are literals; real timers come back after every test.
describe("copyrightLine with the default clock", () => {
  afterEach(() => {
    vi.useRealTimers();
  });

  it("uses the system clock's year", () => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date(2031, 5, 15, 12));
    expect(copyrightLine("Acme", 2029)).toBe("© 2029–2031 Acme");
  });

  it("names the one year in the first year", () => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date(2031, 5, 15, 12));
    expect(copyrightLine("Acme", 2031)).toBe("© 2031 Acme");
  });
});
