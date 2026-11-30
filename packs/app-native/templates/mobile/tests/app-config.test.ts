import { describe, expect, test } from "vitest";
import app from "../app.json";

// new-app wrote com.example.<name> in both places. Set your own before the first store upload: it cannot change
// after. These tests keep holding once you have.
const ids: [string, string][] = [
  ["ios.bundleIdentifier", app.expo.ios.bundleIdentifier],
  ["android.package", app.expo.android.package],
];

describe("app.json", () => {
  test("has a name and a slug", () => {
    expect(app.expo.name.trim()).not.toBe("");
    expect(app.expo.slug).toMatch(/^[a-z0-9][a-z0-9-]*$/);
  });

  test("has a URL scheme that deep links can use", () => {
    // RFC 3986: a letter, then letters, digits, "+", "-" or ".".
    expect(app.expo.scheme).toMatch(/^[a-z][a-z0-9+.-]*$/);
  });

  test("uses the same app id for both stores", () => {
    expect(app.expo.ios.bundleIdentifier).toBe(app.expo.android.package);
  });

  test.each(ids)("%s is a reverse-domain id of two or more parts", (_field, id) => {
    expect(id).toMatch(/^[A-Za-z][A-Za-z0-9_-]*(\.[A-Za-z][A-Za-z0-9_-]*)+$/);
  });

  // Java, and so Android, refuses a package part that starts with a digit or has a dash. new-app prefixes "app" to a
  // name that starts with a digit and drops its dashes; an id you set yourself has to keep to the same rule.
  test.each(ids)("%s has no part that starts with a digit and no dash", (_field, id) => {
    const parts = id.split(".");
    expect(parts.filter((part) => /^[0-9]/.test(part))).toEqual([]);
    expect(parts.filter((part) => part.includes("-"))).toEqual([]);
  });
});
