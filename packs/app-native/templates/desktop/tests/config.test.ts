import { describe, expect, it } from "vitest";
import conf from "../src-tauri/tauri.conf.json";

describe("tauri.conf.json", () => {
  it("names the product", () => {
    expect(conf.productName).toBeTruthy();
  });

  it("has a reverse-domain identifier", () => {
    // new-app wrote com.example.<name>. Set your own before you give the app to anyone: signing keys the app to it.
    expect(conf.identifier).toMatch(/^[A-Za-z][A-Za-z0-9-]*(\.[A-Za-z][A-Za-z0-9-]*)+$/);
  });
});
