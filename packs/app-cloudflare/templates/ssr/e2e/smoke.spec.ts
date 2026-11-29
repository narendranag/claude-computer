import { expect, test } from "@playwright/test";

test("the home page is rendered on the server", async ({ request }) => {
  const res = await request.get("/");
  expect(res.status()).toBe(200);
  expect(await res.text()).toContain("<h1");
});

test("the health route answers and names what is missing", async ({ request }) => {
  const res = await request.get("/api/health");
  const body = await res.json();
  expect(Array.isArray(body.missing)).toBe(true);
  expect(res.status()).toBe(body.ok ? 200 : 503);
});
