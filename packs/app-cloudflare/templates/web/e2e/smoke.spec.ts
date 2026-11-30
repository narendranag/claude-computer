import { expect, test } from "@playwright/test";

test("the home page renders its title and heading", async ({ page }) => {
  await page.goto("/");
  await expect(page).toHaveTitle("__NAME__");
  await expect(page.getByRole("heading", { level: 1 })).toHaveText("__NAME__");
});

test("the notes route answers an empty list on a new database", async ({ request }) => {
  const res = await request.get("/api/notes");
  expect(res.status()).toBe(200);
  expect(await res.json()).toEqual([]);
});

test("an unknown API route is not found", async ({ request }) => {
  const res = await request.get("/api/nothing-here");
  expect(res.status()).toBe(404);
});
