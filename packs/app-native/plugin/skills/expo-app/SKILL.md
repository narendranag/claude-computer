---
name: expo-app
description: Build, test and ship a phone app on Expo (React Native) with the app-native pack — `new-app mobile`, app.json and the app id, config plugins, the generated ios/ and android/ folders, EAS Build, Submit and Update, a minimum-version check, and Expo SDK upgrades. Use whenever a task touches a phone app, an iOS or Android build, a store upload, TestFlight, an app id or an over-the-air fix, even when the word Expo is not used.
---

# Phone apps on Expo

Expo (React Native, TypeScript) with Expo Router, from `create-expo-app`'s default template. One codebase builds for iOS and Android. This skill follows the `mobile` scaffold's `justfile` and never replaces it.

## Start one

```sh
claude-computer pack add app-native
new-app mobile <name> --dry-run     # the steps first
new-app mobile <name>
```

`new-app` runs `create-expo-app`, installs Biome and vitest, sets the `lint`, `typecheck`, `test` and `bundle` scripts, writes the project's files and commits. It needs `node` and `pnpm`; nothing needs an account. Then `cd <name> && just setup && just run`: press `i` for the iOS simulator (needs Xcode), `a` for an Android emulator, or scan the QR code with Expo Go on a phone.

Expo changes in every SDK release, so what you remember of it may be wrong. Before touching an Expo or React Native API, read the SDK version in `package.json` and the docs for it (`https://docs.expo.dev/llms.txt`).

## What the checks do

| Recipe           | Runs                                                             |
| ---------------- | ---------------------------------------------------------------- |
| `just lint`      | Biome (`biome check .`)                                          |
| `just typecheck` | `tsc` over `tsconfig.check.json`, which leaves out `*.web.ts(x)` |
| `just test`      | vitest                                                           |
| `just bundle`    | `expo export` for iOS and Android: a JavaScript bundle, unsigned |

CI runs all four. `bundle` proves the app still builds without a store account; it is not a store build. Tests go in `tests/` and run under `vitest.config.mts` (no retries, no `.only`); before you write or change one, load the `testing` skill.

## Native folders are generated

`ios/` and `android/` are not committed (the starter's `.gitignore` lists them). Put native settings in `app.json` or a config plugin, never in Xcode or Gradle files. `pnpm expo prebuild --clean` regenerates them. If a native fix seems to need a hand edit, write a config plugin.

## The app id

`new-app` writes `com.example.<name>` as `ios.bundleIdentifier` and `android.package` in `app.json`. Change both to an id under a domain you own before the first store upload: it cannot change after. The same string goes in both places.

## The API and the minimum version

An installed build cannot be repointed, so:

- The app calls a versioned API at an address that never changes (`/api/v1/…` on a domain you own).
- The API can tell a build is too old, and the app then shows an update screen. Send the app version in a header on every call.
- A breaking change is `/api/v2`; keep `v1` until the minimum version has passed it.

## Shipping (the person's steps)

- **A build in the cloud:** `just build` runs `eas build` and needs an Expo account (`pnpm dlx eas-cli login`, `eas init` once). A local build with `eas build --local` needs Xcode and the Android toolchain on the machine.
- **The stores:** TestFlight and the App Store need a paid Apple Developer Program account; Google Play needs a Play developer account. Signing keys and upload tokens belong in your secrets store, never in the repo. An agent does not log in, sign or upload.
- **EAS Update** ships JavaScript-only fixes to installed apps. A native change, a new config plugin or an SDK change is a store release: never ship one as an update. Set a runtime version policy so an update never reaches a build it cannot run on.
- Before the first store upload, check the app against the store's current review guidelines; rejections are common for a missing privacy policy, account deletion, or a permission with no purpose string.

## SDK upgrades

Move to each new Expo SDK within a few months of its release: `pnpm expo install expo@latest`, then `pnpm expo install --fix`, `pnpm expo prebuild --clean`, `just lint typecheck test bundle`, and a run on a device. Note it in `DECISIONS.md`.

## Errors and secrets

A hosted error tracker (Sentry's SDK, `@sentry/react-native`, works with any Sentry-compatible service) takes a DSN from the build's environment, never from a file in the repo. Other secrets follow the project's `CLAUDE.md`: never in a `.env`, never committed.
