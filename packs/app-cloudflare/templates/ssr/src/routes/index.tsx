import { createFileRoute } from "@tanstack/react-router";
import { createServerFn } from "@tanstack/react-start";

// Runs on the server, in the Worker; the page is rendered with its result.
const getRenderedAt = createServerFn({ method: "GET" }).handler(() => new Date().toISOString());

export const Route = createFileRoute("/")({
  loader: () => getRenderedAt(),
  component: Home,
});

function Home() {
  const renderedAt = Route.useLoaderData();
  return (
    <main>
      <h1>__NAME__</h1>
      <p>Rendered on the server at {renderedAt}.</p>
    </main>
  );
}
