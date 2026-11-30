import { describe, expect, test } from "vitest";
import pkg from "../package.json";
import conf from "../src-tauri/tauri.conf.json";

// MAJOR.MINOR.PATCH, then an optional pre-release: what Tauri's bundler and updater accept.
const VERSION = /^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$/;

describe("tauri.conf.json", () => {
  test("has a product name", () => {
    expect(conf.productName.trim()).not.toBe("");
  });

  test("has a reverse-domain identifier", () => {
    // new-app wrote com.example.<name>. Set your own before you give the app to anyone: signing keys the app to it.
    expect(conf.identifier).toMatch(/^[A-Za-z][A-Za-z0-9-]*(\.[A-Za-z][A-Za-z0-9-]*)+$/);
  });

  test("has a version of the form MAJOR.MINOR.PATCH", () => {
    expect(conf.version).toMatch(VERSION);
  });

  test("has the version package.json has", () => {
    expect(conf.version).toBe(pkg.version);
  });
});

// The edges of the version rule, so a bump to "1.2" or "v1.2.3" is caught by name when it fails above.
describe("the version rule", () => {
  test.each([
    ["0.1.0", true],
    ["10.20.30", true],
    ["1.2.3-beta.1", true],
    ["1.2", false],
    ["v1.2.3", false],
    ["1.2.3.4", false],
    ["", false],
  ])("%j is accepted: %s", (version, accepted) => {
    expect(VERSION.test(version)).toBe(accepted);
  });
});
