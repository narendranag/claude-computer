import { cloudflare } from "@cloudflare/vite-plugin";
import { tanstackStart } from "@tanstack/react-start/plugin/vite";
import viteReact from "@vitejs/plugin-react";
import { defineConfig } from "vite";

// TanStack Start on one Worker. The Cloudflare plugin runs the server side ("ssr") in workerd; the
// React plugin comes after Start's. In CI there is no Cloudflare login: bindings that only run
// remotely (Workers AI) stay local there, or `vite preview` asks for an API token and E2E fails.
export default defineConfig({
  plugins: [
    cloudflare({ viteEnvironment: { name: "ssr" }, remoteBindings: !process.env.CI }),
    tanstackStart(),
    viteReact(),
  ],
});
