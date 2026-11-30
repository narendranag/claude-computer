import { expect, test } from "@playwright/test";

test("the home page is rendered on the server, with its title and heading", async ({ request }) => {
  const res = await request.get("/");
  expect(res.status()).toBe(200);
  const html = await res.text();
  expect(html).toContain("<title>__NAME__</title>");
  expect(html).toMatch(/<h1[^>]*>__NAME__<\/h1>/);
});

test("the home page says when the server rendered it", async ({ request }) => {
  const html = await (await request.get("/")).text();
  expect(html).toMatch(/Rendered on the server at (?:<!-- -->)?\d{4}-\d{2}-\d{2}T/);
});

test("an unknown page is not found", async ({ request }) => {
  const res = await request.get("/nothing-here");
  expect(res.status()).toBe(404);
});
