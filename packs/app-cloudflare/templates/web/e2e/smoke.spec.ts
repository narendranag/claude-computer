import { expect, test } from "@playwright/test";

test("the home page renders", async ({ page }) => {
  await page.goto("/");
  await expect(page).toHaveTitle(/.+/);
  await expect(page.getByRole("heading", { level: 1 })).toBeVisible();
});

test("the health route answers and names what is missing", async ({ request }) => {
  const res = await request.get("/api/health");
  const body = await res.json();
  expect(Array.isArray(body.missing)).toBe(true);
  expect(res.status()).toBe(body.ok ? 200 : 503);
});
