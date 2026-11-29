import { describe, expect, it } from "vitest";
import app from "../app.json";

describe("app.json", () => {
  it("names the app and its URL scheme", () => {
    expect(app.expo.name).toBeTruthy();
    expect(app.expo.scheme).toBeTruthy();
  });

  it("has an app id for each store", () => {
    // new-app wrote com.example.<name>. Set your own before the first store upload: it cannot change after.
    expect(app.expo.ios.bundleIdentifier).toMatch(
      /^[A-Za-z][A-Za-z0-9-]*(\.[A-Za-z][A-Za-z0-9-]*)+$/,
    );
    expect(app.expo.android.package).toMatch(/^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$/);
  });
});
