import cloudflare from "@astrojs/cloudflare";
import { defineConfig } from "astro/config";

// Pages are built to static files; a route that sets `export const prerender = false` (like /health)
// runs in the Worker. Set `site` to the real address before you publish a sitemap or canonical links.
export default defineConfig({
  adapter: cloudflare(),
});
