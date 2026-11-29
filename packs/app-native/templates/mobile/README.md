# __NAME__

_One sentence: what this phone app does and who it is for._

An Expo (React Native) app with Expo Router, started with `new-app mobile`.

## Run

```sh
just setup      # install dependencies
just run        # start Expo; press i for the iOS simulator, a for an Android emulator, or scan the QR code with Expo Go
just test       # vitest
just lint       # Biome
just typecheck  # tsc
just bundle     # the JavaScript bundles for iOS and Android, as CI builds them
just build      # an EAS build in Expo's cloud (needs an Expo account)
```

## Before you ship

The app id is `com.example.<name>` in `app.json` (`ios.bundleIdentifier` and `android.package`). Change both to one you own before the first store upload; it cannot change after.

## More

- `CLAUDE.md` says how the project is built and run, for a person or an agent starting here.
- `TASKS.md` has what is next; `DECISIONS.md` has what was decided and why.
- `.github/workflows/ci.yml` is fast CI: a commit that changes only notes runs only the Markdown check.
