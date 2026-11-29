import { createRouter } from "@tanstack/react-router";
import { routeTree } from "./routeTree.gen";

// routeTree.gen.ts is written by `vite dev` and `vite build` from the files in src/routes.
export function getRouter() {
  return createRouter({ routeTree, scrollRestoration: true });
}
