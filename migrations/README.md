# Migrations

A release sometimes changes something outside itself: a file in your instance, a setting, a folder
layout. A migration is the script that makes that change on your instance when you update to the
release. There are none yet.

## The contract

- **One script per release that needs one**, named for the release tag: `migrations/v1.2.0.sh`. A
  release with nothing to change has no script.
- **`claude-computer update` runs it** after the release is checked out and before it is switched to.
  It runs every script from the release you are on (exclusive) up to the one you are going to
  (inclusive), oldest first, so skipping releases skips nothing.
- **It is run as `bash <script>`**, with your instance as the working directory and these in the
  environment: `CC_HOME` (your instance) and `CC_PRODUCT` (the release being installed).
- **It is idempotent.** Running it twice leaves the same result: check before you change. A failed
  update is run again.
- **It exits non-zero to abort.** The update stops, the current release stays current, and nothing
  after the failed script runs. Say what went wrong on stderr; the person reading it has the update
  in front of them.
- **It touches only `CC_HOME`.** It does not edit the release folders (they are read-only), and it
  does not read or write secrets values. A step that needs the owner (a sign-in, a new key) is a
  line in the CHANGELOG's "Migrating" section, not a script.
- **bash 3.2**, like the rest of the tools: no associative arrays, no `mapfile`.

A script is also in the changelog: say in the release's `### Migrating from <previous>` section what it
does, since that is what the person is asked to read before saying yes.

## An example

```bash
#!/usr/bin/env bash
# v1.2.0: brains.toml moves from `folders = [...]` to `[[brain]]` tables.
set -euo pipefail
: "${CC_HOME:?CC_HOME is not set}"
f="$CC_HOME/brains.toml"
[ -f "$f" ] || exit 0
grep -q '^folders' "$f" || exit 0 # already migrated
# ...rewrite the file, then check it...
```
