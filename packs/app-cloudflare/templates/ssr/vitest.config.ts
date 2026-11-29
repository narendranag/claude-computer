import { defineConfig } from "vitest/config";

// Plain Node, without the Cloudflare plugin: the tests call the Worker's own functions.
export default defineConfig({ test: { include: ["test/**/*.test.ts"] } });
