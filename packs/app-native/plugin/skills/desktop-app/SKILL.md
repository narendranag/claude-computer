---
name: desktop-app
description: Build, test, package and release a Mac or desktop app on Tauri v2 around a web front end with the app-native pack — `new-app desktop`, tauri.conf.json and the identifier, capabilities, Rust and Xcode prerequisites, `just build-debug` and `just build`, signing and notarization, and when a web app or Swift fits better. Use whenever a task touches a desktop or menu-bar app, an .app or .dmg, `tauri.conf.json`, `src-tauri` or code signing, even when the word desktop is not used.
---

# Desktop apps on Tauri

First ask whether the web app, installed from the browser (a PWA), is enough. If not, Tauri v2 wraps a web front end (here Vite, React and TypeScript) in a native window with a small Rust shell: a `.app` of a few megabytes, not a bundled browser. Swift with SwiftUI fits a Mac-only tool that lives on OS hooks; it is not a scaffold here.

## Start one

```sh
claude-computer pack add app-native
new-app desktop <name> --dry-run     # the steps first
new-app desktop <name>
```

It needs `node`, `pnpm`, Rust and Xcode's Command Line Tools. `brew install rustup` then `rustup default stable` once (put `$(brew --prefix rustup)/bin` on PATH), and `xcode-select --install`. `new-app` runs `create-tauri-app` with the `react-ts` template, installs Biome and vitest, sets `lint`, `typecheck` and `test`, writes the project's files and commits. No account is needed.

## The recipes

| Recipe             | Does                                                                                 |
| ------------------ | ------------------------------------------------------------------------------------ |
| `just run`         | `tauri dev`: the app with hot reload (the first run compiles the Rust side, minutes) |
| `just lint`        | Biome                                                                                |
| `just typecheck`   | `tsc`                                                                                |
| `just test`        | vitest                                                                               |
| `just build-debug` | a debug `.app`, unsigned: the quick proof that the Rust side and the front end build |
| `just build`       | a release build: the `.app` and the `.dmg` in `src-tauri/target/release/bundle/`     |

CI runs lint, typecheck, test and the front end's `pnpm build` on a Linux runner; it does not compile Rust. Run `just build-debug` before a release. Tests go in `tests/` and run under `vitest.config.ts` (no retries, no `.only`); before you write or change one, load the `testing` skill.

## Where things are

- `src/` is the front end. Call native code with `@tauri-apps/api` (`invoke`) and Tauri's plugins; write Rust only when no plugin does the job.
- `src-tauri/tauri.conf.json` has the product name, version, window and the **identifier**. `new-app` writes `com.example.<name>`; set an id you own before you give the app to anyone, since signing and the app's saved data are keyed to it.
- `src-tauri/capabilities/` says which native calls the front end may make. A plugin that is not listed there is refused at runtime: add the permission.
- `"csp": null` in the starter turns the content security policy off. Set one before release.
- Commit `src-tauri/Cargo.lock` after the first build; never `src-tauri/target/`.

## Spike first

Test the risky platform piece (a camera, WebRTC in the web view, a global shortcut) in a short throwaway spike, with a written fallback, before building around it. Record the verdict in `DECISIONS.md`.

## Signing and release (the person's steps)

- **For yourself:** a debug or unsigned build runs on the Mac that made it. A changing signing identity makes the Keychain ask again after each rebuild, so use one stable identity locally if you sign at all.
- **For other people:** a Developer ID Application certificate and notarization (`xcrun notarytool`, then `xcrun stapler`) need a paid Apple Developer Program account. Without them Gatekeeper warns on every other Mac. The scaffold has no release workflow: add one that builds on a macOS runner when you are ready, with the certificate and notarization credentials as that repository's secrets.
- An agent does not log in, sign, notarize or publish a release. Keep the previous build when you replace one, so a bad release can be rolled back.

## Long-lived windows

A web view that stays open grows: set a memory budget, measure it, and recycle the window past it. An app that must stay running also turns off automatic termination.
