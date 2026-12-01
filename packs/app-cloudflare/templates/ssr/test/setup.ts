// Runs before every test file. With isolate: false (vitest.config.ts) a worker keeps its modules between files, so a
// test that fakes the clock and forgets to put it back would reach the next file: real timers come back after each test.
import { afterAll, afterEach, vi } from "vitest";

afterEach(() => {
  vi.useRealTimers();
});

// Isolated runs (vitest.mutate.config.ts sets TEST_ISOLATED): each file starts its own miniflare, stopped here. The
// hooks of setupFiles are registered first, so this runs after the file's own afterAll. Imported lazily, so a unit
// file never loads wrangler.
if (process.env.TEST_ISOLATED) {
  afterAll(async () => {
    const { disposeShared } = await import("./support");
    await disposeShared();
  });
}
