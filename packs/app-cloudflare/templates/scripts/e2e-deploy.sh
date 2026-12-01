#!/usr/bin/env bash
# e2e-deploy.sh — the full E2E suite, in deploy mode, before anything ships (docs/CI.md, "The deploy gate" 3-5).
#
# Usage: scripts/e2e-deploy.sh [--force] [--skip-e2e]
#   (none)       run `playwright test` with E2E_DEPLOY=1, unless this commit already passed (the stamp)
#   --force      run even when the stamp says it passed (`just e2e-full` uses it)
#   --skip-e2e   the owner's alone: refused when CLAUDECODE is set, as in a Claude Code session. Prints a loud line and
#                records E2E=skipped, so the deploy passes `--var E2E_STATUS:skipped` to wrangler and the health route
#                says `"e2e": "skipped"`, which `ci-check` reports.
#
# Deploy mode (playwright.config.ts): a fresh server on its own port E2E_PORT (default 4319), never one already
# running; forbidOnly always. Workers come from E2E_WORKERS (default 4).
# One suite at a time per machine: a lock directory ${TMPDIR:-/tmp}/cc-e2e.lock, shared by every project; a second run
# waits with a message (E2E_LOCK_WAIT seconds between looks, default 5; E2E_LOCK_TIMEOUT seconds in all, default 1800).
# The stamp, .git/e2e-stamp, records HEAD's sha, the Playwright version and `result=passed`: a retried deploy skips
# the suite, and so does a deploy where everything since the stamped commit is content (.github/ci/config). It is
# written only for a clean tree, since a dirty one tested something no commit holds.
# The result of this run (passed, stamped or skipped) is written to .git/e2e-status and printed as the last line,
# E2E=<result>.
#
# Run it from the app's folder (the justfile does): the project's root, or the subfolder an app lives in.
#
# Exit codes: 0 passed, stamped or skipped · 1 the suite failed, a lock timeout or --skip-e2e refused · 2 usage ·
# 3 pnpm missing
set -euo pipefail
# ci-lib.sh is the project's own copy (.github/ci/), next to the config it reads: at the root of the project, or, for an
# app in a subfolder (ci-sync --app-dir), at the root of the repo that holds it.
ci_lib="$(dirname "${BASH_SOURCE[0]}")/../.github/ci/ci-lib.sh"
[ -f "$ci_lib" ] || ci_lib="$(git rev-parse --show-toplevel)/.github/ci/ci-lib.sh"
# shellcheck source=/dev/null
. "$ci_lib"
ci_load_config

force=0 skip=0
for a in "$@"; do
  case "$a" in
    --force) force=1 ;;
    --skip-e2e) skip=1 ;;
    *) echo "usage: scripts/e2e-deploy.sh [--force] [--skip-e2e]" >&2; exit "$EX_USAGE" ;;
  esac
done

stamp="$(git rev-parse --git-path e2e-stamp)"
status="$(git rev-parse --git-path e2e-status)"
say() { echo "e2e-deploy: $*" >&2; }
record() { printf '%s\n' "$1" >"$status"; echo "E2E=$1"; }

if [ "$skip" -eq 1 ]; then
  if [ -n "${CLAUDECODE:-}" ]; then
    say "--skip-e2e is the owner's alone, never a Claude Code session's: refused"
    exit "$EX_FAIL"
  fi
  say "!!!! SKIPPING THE E2E SUITE: this deploy ships without it, and production will say E2E_STATUS=skipped !!!!"
  record skipped
  exit 0
fi

command -v pnpm >/dev/null || { say "pnpm is not installed"; exit "$EX_DEPS"; }
[ -n "$(ls playwright.config.* 2>/dev/null)" ] || { say "no playwright.config.*: no suite to run"; record passed; exit 0; }

head="$(git rev-parse HEAD)"
clean=0
[ -z "$(git status --porcelain)" ] && clean=1
pw="$(pnpm exec playwright --version | awk '{print $NF}')"
[ -n "$pw" ] || { say "could not read the Playwright version"; exit "$EX_FAIL"; }

# Does the stamp vouch for HEAD: the same commit, or only content since the stamped one, on this Playwright version.
stamped() {
  [ -f "$stamp" ] || return 1
  local s p r f
  s="$(sed -n 's/^sha=//p' "$stamp")" p="$(sed -n 's/^playwright=//p' "$stamp")" r="$(sed -n 's/^result=//p' "$stamp")"
  [ "$r" = passed ] && [ "$p" = "$pw" ] && [ -n "$s" ] || return 1
  [ "$s" = "$head" ] && return 0
  git merge-base --is-ancestor "$s" "$head" 2>/dev/null || return 1
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if ci_is_code "$f"; then return 1; fi
  done < <(git diff --name-only --no-renames "$s" "$head")
  return 0
}
# Exits 0 with the result recorded when the stamp already vouches for this commit (and it is not --force).
skip_if_stamped() {
  if [ "$force" -eq 0 ] && [ "$clean" -eq 1 ] && stamped; then
    say "the full suite already passed for this commit ($(sed -n 's/^sha=//p' "$stamp" | cut -c1-9), Playwright $pw): not run again"
    record passed
    exit 0
  fi
}
skip_if_stamped

# One suite at a time on this machine.
lock="${TMPDIR:-/tmp}/cc-e2e.lock"
wait_s="${E2E_LOCK_WAIT:-5}" limit="${E2E_LOCK_TIMEOUT:-1800}" waited=0
until mkdir "$lock" 2>/dev/null; do
  holder="$(cat "$lock/pid" 2>/dev/null || true)"
  if [ -n "$holder" ] && ! kill -0 "$holder" 2>/dev/null; then
    say "removing the lock of a suite that is gone (pid $holder)"
    rm -rf "$lock"
    continue
  fi
  [ "$waited" -lt "$limit" ] || { say "still locked by pid ${holder:-?} after ${limit}s: giving up"; exit "$EX_FAIL"; }
  say "another E2E suite is running (pid ${holder:-?}); waiting for $lock"
  sleep "$wait_s"
  waited=$((waited + wait_s))
done
echo "$$" >"$lock/pid"
trap 'rm -rf "$lock"' EXIT
# The suite that held the lock may have stamped this very commit while this one waited.
skip_if_stamped

say "running the full suite on ${head:0:9}: Playwright $pw, ${E2E_WORKERS:-4} workers, port ${E2E_PORT:-4319}"
h=() # one heavy run per machine through heavy when it is on the PATH, never in CI
if command -v heavy >/dev/null 2>&1 && [ -z "${CI:-}" ]; then h=(heavy --); fi
if E2E_DEPLOY=1 ${h[@]+"${h[@]}"} pnpm exec playwright test --workers "${E2E_WORKERS:-4}"; then
  if [ "$clean" -eq 1 ]; then
    printf 'sha=%s\nplaywright=%s\nresult=passed\n' "$head" "$pw" >"$stamp"
  else
    say "the tree is not clean: the suite passed, but no stamp is written"
  fi
  record passed
else
  rm -f "$status"
  say "the full suite failed: nothing ships"
  exit "$EX_FAIL"
fi
