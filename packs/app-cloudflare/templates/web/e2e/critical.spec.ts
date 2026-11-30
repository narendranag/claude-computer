// The critical path, with each page checked for accessibility violations (docs/TESTING.md, "Layers" 2 and 3).
// `@critical` tests run on every push in CI (`--grep @critical`); the rest of the suite runs before a deploy.
// This template has no sign-in and no write yet: when the app gets them, the sign-in and the main write are the next
// two tests here.
import AxeBuilder from "@axe-core/playwright";
import { expect, test } from "@playwright/test";

test("the home page has no accessibility violations", { tag: "@critical" }, async ({ page }) => {
  await page.goto("/");
  await expect(page.getByRole("heading", { level: 1, name: "__NAME__" })).toBeVisible();
  const { violations } = await new AxeBuilder({ page }).analyze();
  expect(violations).toEqual([]);
});

test("the About page opens from the home page and has no violations", { tag: "@critical" }, async ({
  page,
}) => {
  await page.goto("/");
  await page.getByRole("link", { name: "About" }).click();
  await expect(page).toHaveURL(/\/about$/);
  await expect(page.getByRole("heading", { level: 1, name: "About" })).toBeVisible();
  const { violations } = await new AxeBuilder({ page }).analyze();
  expect(violations).toEqual([]);
});

test("the health route says ok, with the database answering", { tag: "@critical" }, async ({
  request,
}) => {
  const res = await request.get("/api/health");
  expect(res.status()).toBe(200);
  expect(await res.json()).toMatchObject({ ok: true, missing: [], db: "ok" });
});
