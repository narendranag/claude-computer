import { cloudflare } from "@cloudflare/vite-plugin";
import react from "@vitejs/plugin-react";
import { defineConfig } from "vite";

// One Vite build: the React app (dist/client) and the Worker (src/worker/index.ts) together.
// `vite dev` runs both in workerd, with a local D1.
// In CI there is no Cloudflare login: bindings that only run remotely (Workers AI) stay local
// there, or `vite preview` asks for an API token and E2E fails. The built wrangler.json still
// deploys them.
export default defineConfig({
  plugins: [react(), cloudflare({ remoteBindings: !process.env.CI })],
});
