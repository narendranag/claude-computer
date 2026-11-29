import { cloudflare } from "@cloudflare/vite-plugin";
import react from "@vitejs/plugin-react";
import { defineConfig } from "vite";

// One Vite build: the React app (dist/client) and the Worker (src/worker/index.ts) together.
// `vite dev` runs both in workerd, with a local D1.
export default defineConfig({ plugins: [react(), cloudflare()] });
