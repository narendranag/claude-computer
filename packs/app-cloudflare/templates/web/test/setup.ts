// Runs before every test file. With isolate: false (vitest.config.ts) a worker keeps its modules between files, so a
// test that fakes the clock and forgets to put it back would reach the next file: real timers come back after each test.
import { afterEach, vi } from "vitest";

afterEach(() => {
  vi.useRealTimers();
});
