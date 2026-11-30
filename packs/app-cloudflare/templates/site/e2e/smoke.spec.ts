import { expect, test } from "@playwright/test";

test("the home page renders its title and heading", async ({ page }) => {
  await page.goto("/");
  await expect(page).toHaveTitle("__NAME__");
  await expect(page.getByRole("heading", { level: 1 })).toHaveText("__NAME__");
});

test("an unknown page is not found", async ({ request }) => {
  const res = await request.get("/nothing-here");
  expect(res.status()).toBe(404);
});
