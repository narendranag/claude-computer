#!/usr/bin/env bash
# packs/app-cloudflare/tests/e2e-deploy.sh — templates/scripts/e2e-deploy.sh, the full E2E suite before a deploy, in
# throwaway git repos laid out like a scaffold.
#
# Usage: ./packs/app-cloudflare/tests/e2e-deploy.sh
#
# Offline: `pnpm` is a stub; `pnpm exec playwright --version` answers $PW_VERSION and `playwright test` logs its
# arguments and E2E_DEPLOY/E2E_PORT to $PW_LOG, sleeps $PW_SLEEP and exits $PW_EXIT. TMPDIR is a folder of the test's own,
# so the lock never touches a real suite's.
# Cases: (1) deploy mode: E2E_DEPLOY=1, 4 workers by default, E2E_WORKERS, a stamp and a status on success ·
# (1b) the suite runs through heavy when it is on the PATH and CI is unset ·
# (2) the stamp: the same commit, content only since it, and --force skip or rerun; a code commit, a new Playwright
# version, a dirty tree and a failed run don't skip · (3) the lock: a live holder makes it wait and then give up, a dead
# holder's lock is removed, it is released after a pass and a failure, two suites never overlap and the second skips what
# the first stamped · (4) --skip-e2e: refused when CLAUDECODE is set, otherwise loud, E2E=skipped, nothing run ·
# (5) usage, no suite, no pnpm, no config (the defaults apply) · (6) the status file the deploy reads
#
# Exit codes: 0 every case passed · 1 a case failed
# SC2015: `ok` and `bad` never fail.
# shellcheck disable=SC2015
set -uo pipefail

cd "$(dirname "$0")/../../.." || exit 1
ROOT_DIR="$PWD"
SCRIPT="$ROOT_DIR/packs/app-cloudflare/templates/scripts/e2e-deploy.sh"
[ -x "$SCRIPT" ] || { echo "e2e-deploy.sh: $SCRIPT is missing or not executable" >&2; exit 1; }

W="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-e2edeploy-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$W"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }

mkdir -p "$W/bin" "$W/tmp"
cat > "$W/bin/pnpm" <<'EOF2'
#!/bin/sh
[ "$1" = exec ] && [ "$2" = playwright ] || exit 0
shift 2
case "$1" in
  --version) echo "Version ${PW_VERSION:-1.99.0}" ;;
  test)
    echo "start $$ $* E2E_DEPLOY=${E2E_DEPLOY:-} E2E_PORT=${E2E_PORT:-}" >> "${PW_LOG:-/dev/null}"
    [ -z "${PW_SLEEP:-}" ] || sleep "$PW_SLEEP"
    echo "end $$" >> "${PW_LOG:-/dev/null}"
    exit "${PW_EXIT:-0}" ;;
esac
EOF2
# heavy: logs that it ran the suite (arguments as they came), then runs what follows `--`.
cat > "$W/bin/heavy" <<'EOF2'
#!/bin/sh
echo "heavy $*" >> "${HEAVY_LOG:-/dev/null}"
[ "$1" != -- ] || shift
exec "$@"
EOF2
chmod +x "$W/bin/pnpm" "$W/bin/heavy"
export HEAVY_LOG="$W/heavy.log"

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export PW_LOG="$W/pw.log"

R=""
n=0
# A repo laid out like a scaffold: the script, ci-lib.sh and the config the way new-app writes them, a Playwright
# config and some code, one commit.
fresh() {
  n=$((n + 1)); R="$W/r$n"
  mkdir -p "$R/scripts" "$R/.github/ci" "$R/src"
  cp "$SCRIPT" "$R/scripts/e2e-deploy.sh"
  cp "$ROOT_DIR/lib/ci/ci-lib.sh" "$R/.github/ci/ci-lib.sh"
  printf "CC_CI=1\nCI_SKIP='*.md docs/*'\nCI_KEEP='.github/* src/* public/* content/* e2e/* test/* tests/* drizzle/*'\n" > "$R/.github/ci/config"
  echo "export default {};" > "$R/playwright.config.ts"
  echo "a" > "$R/src/app.ts"; echo "# r" > "$R/README.md"
  git -C "$R" init -q -b main && git -C "$R" add -A && git -C "$R" commit -q -m base
  : > "$PW_LOG"; rm -rf "$W/tmp/cc-e2e.lock"
  unset PW_EXIT PW_SLEEP PW_VERSION
}
commit() {
  local msg="$1" f; shift
  for f in "$@"; do mkdir -p "$R/$(dirname "$f")"; echo "$msg" >> "$R/$f"; done
  git -C "$R" add -A && git -C "$R" commit -q -m "$msg"
}
# run [args…]: exit code of the script in $R (a session of the owner's: no CLAUDECODE); its output in $W/log.
run() { (cd "$R" && env -u CLAUDECODE PATH="$W/bin:$PATH" TMPDIR="$W/tmp" E2E_LOCK_WAIT=1 E2E_LOCK_TIMEOUT=2 scripts/e2e-deploy.sh "$@" > "$W/log" 2>&1); }
suites() { grep -c '^start' "$PW_LOG" || true; }
stamp() { cat "$R/.git/e2e-stamp" 2> /dev/null || echo none; }

echo "(1) deploy mode"
fresh; run; rc=$?
if [ "$rc" = 0 ]; then ok "a passing suite exits 0"; else bad "a passing suite exits 0 (exit $rc)"; fi
if [ "$(suites)" = 1 ]; then ok "playwright test ran once"; else bad "playwright test ran once ($(tr '\n' ' ' < "$W/log"))"; fi
if grep -q 'E2E_DEPLOY=1' "$PW_LOG"; then ok "with E2E_DEPLOY=1"; else bad "with E2E_DEPLOY=1 ($(tr '\n' ' ' < "$W/log"))"; fi
if grep -q -- '--workers 4' "$PW_LOG"; then ok "and 4 workers by default"; else bad "and 4 workers by default ($(tr '\n' ' ' < "$W/log"))"; fi
if [ "$(tail -1 "$W/log")" = "E2E=passed" ]; then ok "prints E2E=passed last"; else bad "prints E2E=passed last ($(tr '\n' ' ' < "$W/log"))"; fi
if [ "$(cat "$R/.git/e2e-status")" = passed ]; then ok "writes the status"; else bad "writes the status ($(tr '\n' ' ' < "$W/log"))"; fi
H="$(git -C "$R" rev-parse HEAD)"
if [ "$(stamp)" = "$(printf 'sha=%s\nplaywright=1.99.0\nresult=passed' "$H")" ]; then ok "stamps the commit, the Playwright version and the result"; else bad "stamps the commit, the Playwright version and the result ($(tr '\n' ' ' < "$W/log"))"; fi
fresh; E2E_WORKERS=2 E2E_PORT=4555 run
if grep -q -- '--workers 2' "$PW_LOG"; then ok "E2E_WORKERS=2 gives 2 workers"; else bad "E2E_WORKERS=2 gives 2 workers ($(tr '\n' ' ' < "$W/log"))"; fi
if grep -q 'E2E_PORT=4555' "$PW_LOG"; then ok "E2E_PORT reaches the suite"; else bad "E2E_PORT reaches the suite ($(tr '\n' ' ' < "$W/log"))"; fi

echo "(1b) the suite takes its turn through heavy, except in CI"
fresh; : > "$HEAVY_LOG"; (cd "$R" && env -u CLAUDECODE -u CI PATH="$W/bin:$PATH" TMPDIR="$W/tmp" scripts/e2e-deploy.sh > "$W/log" 2>&1); rc=$?
if [ "$rc" = 0 ] && [ "$(cat "$HEAVY_LOG")" = "heavy -- pnpm exec playwright test --workers 4" ]; then ok "heavy runs the playwright suite, once"; else bad "heavy runs the suite ($(cat "$HEAVY_LOG"); $(tr '\n' ' ' < "$W/log"))"; fi
if grep -q 'E2E_DEPLOY=1' "$PW_LOG"; then ok "and E2E_DEPLOY=1 still reaches it"; else bad "E2E_DEPLOY=1 reaches the suite ($(tr '\n' ' ' < "$W/log"))"; fi
fresh; : > "$HEAVY_LOG"; (cd "$R" && env -u CLAUDECODE CI=1 PATH="$W/bin:$PATH" TMPDIR="$W/tmp" scripts/e2e-deploy.sh > "$W/log" 2>&1); rc=$?
if [ "$rc" = 0 ] && [ ! -s "$HEAVY_LOG" ] && [ "$(suites)" = 1 ]; then ok "with CI set the suite runs without heavy"; else bad "CI: no heavy ($(cat "$HEAVY_LOG"); $(tr '\n' ' ' < "$W/log"))"; fi
mkdir -p "$W/noheavy"; ln -sf "$W/bin/pnpm" "$W/noheavy/pnpm"
fresh; : > "$HEAVY_LOG"; (cd "$R" && env -u CLAUDECODE -u CI PATH="$W/noheavy:$(dirname "$(command -v git)"):/usr/bin:/bin" TMPDIR="$W/tmp" scripts/e2e-deploy.sh > "$W/log" 2>&1); rc=$?
if [ "$rc" = 0 ] && [ ! -s "$HEAVY_LOG" ] && [ "$(suites)" = 1 ]; then ok "without heavy on the PATH the suite runs by itself"; else bad "no heavy on the PATH ($(cat "$HEAVY_LOG"); $(tr '\n' ' ' < "$W/log"))"; fi

echo "(2) the stamp"
fresh; run; : > "$PW_LOG"; run; rc=$?
if [ "$rc" = 0 ]; then ok "a second run on the same commit exits 0"; else bad "a second run on the same commit exits 0 (exit $rc)"; fi
if [ "$(suites)" = 0 ]; then ok "and does not run the suite"; else bad "and does not run the suite ($(tr '\n' ' ' < "$W/log"))"; fi
if grep -q 'not run again' "$W/log" && [ "$(tail -1 "$W/log")" = "E2E=passed" ]; then ok "and says so, with E2E=passed"; else bad "and says so, with E2E=passed ($(tr '\n' ' ' < "$W/log"))"; fi
run --force
if [ "$(suites)" = 1 ]; then ok "--force runs it again"; else bad "--force runs it again ($(tr '\n' ' ' < "$W/log"))"; fi
commit "notes" README.md docs/guide.md; : > "$PW_LOG"; run
if [ "$(suites)" = 0 ]; then ok "only content since the stamped commit: not run again"; else bad "only content since the stamped commit: not run again ($(tr '\n' ' ' < "$W/log"))"; fi
commit "code" src/app.ts; run
if [ "$(suites)" = 1 ]; then ok "a code commit since the stamp: runs"; else bad "a code commit since the stamp: runs ($(tr '\n' ' ' < "$W/log"))"; fi
if grep -q "sha=$(git -C "$R" rev-parse HEAD)" "$R/.git/e2e-stamp"; then ok "and the stamp moves to the new commit"; else bad "and the stamp moves to the new commit ($(tr '\n' ' ' < "$W/log"))"; fi
: > "$PW_LOG"; PW_VERSION=2.0.0 run
if [ "$(suites)" = 1 ]; then ok "a new Playwright version: runs again"; else bad "a new Playwright version: runs again ($(tr '\n' ' ' < "$W/log"))"; fi
: > "$PW_LOG"; echo wip >> "$R/src/app.ts"; before="$(stamp)"; PW_VERSION=2.0.0 run
if [ "$(suites)" = 1 ]; then ok "a dirty tree: runs"; else bad "a dirty tree: runs ($(tr '\n' ' ' < "$W/log"))"; fi
if [ "$(stamp)" = "$before" ]; then ok "and writes no stamp"; else bad "and writes no stamp ($(tr '\n' ' ' < "$W/log"))"; fi
if grep -q 'no stamp is written' "$W/log"; then ok "and says why"; else bad "and says why ($(tr '\n' ' ' < "$W/log"))"; fi
git -C "$R" checkout -q -- src/app.ts
fresh; PW_EXIT=1 run; rc=$?
if [ "$rc" = 1 ]; then ok "a failing suite exits 1"; else bad "a failing suite exits 1 ($(tr '\n' ' ' < "$W/log"))"; fi
if [ "$(stamp)" = none ]; then ok "and writes no stamp"; else bad "and writes no stamp ($(tr '\n' ' ' < "$W/log"))"; fi
if [ ! -e "$R/.git/e2e-status" ]; then ok "and no status"; else bad "and no status ($(tr '\n' ' ' < "$W/log"))"; fi
if grep -q 'nothing ships' "$W/log"; then ok "and says nothing ships"; else bad "and says nothing ships ($(tr '\n' ' ' < "$W/log"))"; fi
unset PW_EXIT; : > "$PW_LOG"; run
if [ "$(suites)" = 1 ]; then ok "after a failure the next run runs"; else bad "after a failure the next run runs ($(tr '\n' ' ' < "$W/log"))"; fi
fresh; run; : > "$PW_LOG"; mkdir -p "$R/e2e"; echo t > "$R/e2e/a.spec.ts"; commit "an e2e file" e2e/a.spec.ts; run
if [ "$(suites)" = 1 ]; then ok "a file under e2e/ is code"; else bad "a file under e2e/ is code ($(tr '\n' ' ' < "$W/log"))"; fi

echo "(3) the lock"
fresh; mkdir "$W/tmp/cc-e2e.lock"; sleep 30 & holder=$!; echo "$holder" > "$W/tmp/cc-e2e.lock/pid"
run; rc=$?
kill "$holder" 2> /dev/null; wait "$holder" 2> /dev/null
if [ "$rc" = 1 ] && grep -q 'waiting for' "$W/log" && grep -q 'giving up' "$W/log"; then ok "a live holder: waits, then gives up with exit 1"; else bad "a live holder: waits, then gives up with exit 1 ($(tr '\n' ' ' < "$W/log"))"; fi
if [ "$(suites)" = 0 ]; then ok "and the suite never ran"; else bad "and the suite never ran ($(tr '\n' ' ' < "$W/log"))"; fi
if [ -d "$W/tmp/cc-e2e.lock" ]; then ok "and the other suite's lock is left alone"; else bad "and the other suite's lock is left alone ($(tr '\n' ' ' < "$W/log"))"; fi
fresh; mkdir "$W/tmp/cc-e2e.lock"; echo 999999 > "$W/tmp/cc-e2e.lock/pid"; run; rc=$?
if [ "$rc" = 0 ] && grep -q 'removing the lock' "$W/log" && [ "$(suites)" = 1 ]; then ok "a dead holder's lock is removed and the suite runs"; else bad "a dead holder's lock is removed and the suite runs ($(tr '\n' ' ' < "$W/log"))"; fi
if [ ! -e "$W/tmp/cc-e2e.lock" ]; then ok "the lock is released after a pass"; else bad "the lock is released after a pass ($(tr '\n' ' ' < "$W/log"))"; fi
fresh; PW_EXIT=1 run
if [ ! -e "$W/tmp/cc-e2e.lock" ]; then ok "and after a failure"; else bad "and after a failure ($(tr '\n' ' ' < "$W/log"))"; fi
# Two suites at once: the second waits for the first, then sees its stamp.
fresh; export PW_SLEEP=2
( cd "$R" && env -u CLAUDECODE PATH="$W/bin:$PATH" TMPDIR="$W/tmp" E2E_LOCK_WAIT=1 E2E_LOCK_TIMEOUT=20 scripts/e2e-deploy.sh > "$W/logA" 2>&1 ) &
a=$!
sleep 1
( cd "$R" && env -u CLAUDECODE PATH="$W/bin:$PATH" TMPDIR="$W/tmp" E2E_LOCK_WAIT=1 E2E_LOCK_TIMEOUT=20 scripts/e2e-deploy.sh > "$W/logB" 2>&1 ) &
b=$!
wait "$a"; ra=$?; wait "$b"; rb=$?
unset PW_SLEEP
if [ "$ra" = 0 ] && [ "$rb" = 0 ]; then ok "two suites at once both pass"; else bad "two suites at once both pass ($(tr '\n' ' ' < "$W/log"))"; fi
if grep -q 'waiting for' "$W/logB"; then ok "the second waited"; else bad "the second waited ($(tr '\n' ' ' < "$W/log"))"; fi
if [ "$(suites)" = 1 ] && grep -q 'not run again' "$W/logB"; then ok "and, finding the first's stamp, did not run"; else bad "and, finding the first's stamp, did not run ($(tr '\n' ' ' < "$W/log"))"; fi
fresh; export PW_SLEEP=2
( cd "$R" && env -u CLAUDECODE PATH="$W/bin:$PATH" TMPDIR="$W/tmp" E2E_LOCK_WAIT=1 E2E_LOCK_TIMEOUT=20 scripts/e2e-deploy.sh --force > "$W/logA" 2>&1 ) &
a=$!
sleep 1
( cd "$R" && env -u CLAUDECODE PATH="$W/bin:$PATH" TMPDIR="$W/tmp" E2E_LOCK_WAIT=1 E2E_LOCK_TIMEOUT=20 scripts/e2e-deploy.sh --force > "$W/logB" 2>&1 ) &
b=$!
wait "$a"; wait "$b"; unset PW_SLEEP
if [ "$(awk '{print $1}' "$PW_LOG" | tr '\n' ' ')" = "start end start end " ]; then ok "two forced suites run one after the other (start, end, start, end)"; else bad "two forced suites run one after the other (start, end, start, end) ($(tr '\n' ' ' < "$W/log"))"; fi

echo "(4) --skip-e2e"
fresh; (cd "$R" && env CLAUDECODE=1 PATH="$W/bin:$PATH" TMPDIR="$W/tmp" scripts/e2e-deploy.sh --skip-e2e > "$W/log" 2>&1); rc=$?
if [ "$rc" = 1 ] && grep -q "owner's alone" "$W/log"; then ok "refused in a Claude Code session: exit 1"; else bad "refused in a Claude Code session: exit 1 ($(tr '\n' ' ' < "$W/log"))"; fi
if [ ! -e "$R/.git/e2e-status" ] && [ "$(suites)" = 0 ]; then ok "and nothing recorded or run"; else bad "and nothing recorded or run ($(tr '\n' ' ' < "$W/log"))"; fi
fresh; run --skip-e2e; rc=$?
if [ "$rc" = 0 ]; then ok "allowed otherwise: exit 0"; else bad "allowed otherwise: exit 0 (exit $rc)"; fi
if grep -q 'SKIPPING THE E2E SUITE' "$W/log"; then ok "with a loud line"; else bad "with a loud line ($(tr '\n' ' ' < "$W/log"))"; fi
if [ "$(tail -1 "$W/log")" = "E2E=skipped" ] && [ "$(cat "$R/.git/e2e-status")" = skipped ]; then ok "E2E=skipped printed last and recorded"; else bad "E2E=skipped printed last and recorded ($(tr '\n' ' ' < "$W/log"))"; fi
if [ "$(suites)" = 0 ] && [ "$(stamp)" = none ]; then ok "and the suite did not run, no stamp"; else bad "and the suite did not run, no stamp ($(tr '\n' ' ' < "$W/log"))"; fi
run; if [ "$(cat "$R/.git/e2e-status")" = passed ]; then ok "the next real run replaces the status"; else bad "the next real run replaces the status ($(tr '\n' ' ' < "$W/log"))"; fi
fresh; (cd "$R" && env CLAUDECODE= PATH="$W/bin:$PATH" TMPDIR="$W/tmp" scripts/e2e-deploy.sh --skip-e2e > "$W/log" 2>&1); rc=$?
if [ "$rc" = 0 ]; then ok "an empty CLAUDECODE is not a session"; else bad "an empty CLAUDECODE is not a session (exit $rc)"; fi

echo "(5) usage, no suite, no pnpm, no config"
fresh; run --nope; rc=$?
if [ "$rc" = 2 ]; then ok "an unknown flag: exit 2"; else bad "an unknown flag: exit 2 ($(tr '\n' ' ' < "$W/log"))"; fi
fresh; git -C "$R" rm -q playwright.config.ts; git -C "$R" commit -q -m "no suite"; run; rc=$?
if [ "$rc" = 0 ] && [ "$(suites)" = 0 ]; then ok "no playwright config: nothing to run, exit 0"; else bad "no playwright config: nothing to run, exit 0 ($(tr '\n' ' ' < "$W/log"))"; fi
fresh; mkdir -p "$W/nopnpm"; for t in git dirname basename sed cat ls awk cut; do ln -sf "$(command -v "$t")" "$W/nopnpm/$t"; done
(cd "$R" && env -u CLAUDECODE PATH="$W/nopnpm" TMPDIR="$W/tmp" "$BASH" scripts/e2e-deploy.sh > "$W/log" 2>&1); rc=$?
if [ "$rc" = 3 ]; then ok "no pnpm: exit 3"; else bad "no pnpm: exit 3 ($(tr '\n' ' ' < "$W/log"))"; fi
fresh; rm "$R/.github/ci/config"; run; rc=$?
if [ "$rc" = 0 ] && [ "$(suites)" = 1 ]; then ok "no .github/ci/config: the defaults apply and the suite runs"; else bad "no .github/ci/config: the defaults apply and the suite runs (exit $rc: $(tr '\n' ' ' < "$W/log"))"; fi


echo "(6) the status the deploy hands to the Worker"
fresh; run; st="$(cat "$(git -C "$R" rev-parse --absolute-git-dir)/e2e-status")"
if [ "$st" = passed ]; then ok "git's own path for the status file holds passed after a run"; else bad "git's own path for the status file holds passed after a run ($st)"; fi
fresh; run --skip-e2e; st="$(cat "$(git -C "$R" rev-parse --absolute-git-dir)/e2e-status")"
if [ "$st" = skipped ]; then ok "and skipped after --skip-e2e"; else bad "and skipped after --skip-e2e ($st)"; fi

echo "(7) an app in a subfolder: the script is in apps/scripts, ci-lib.sh and the config are at the repo's root"
n=$((n + 1)); R="$W/r$n"
mkdir -p "$R/.github/ci" "$R/apps/scripts" "$R/apps/src"
cp "$ROOT_DIR/lib/ci/ci-lib.sh" "$R/.github/ci/ci-lib.sh"
cp "$SCRIPT" "$R/apps/scripts/e2e-deploy.sh"
printf "CC_CI=1\nCI_APP_DIR=apps\nCI_SKIP='*'\nCI_KEEP='apps/* scripts/* .github/*'\n" > "$R/.github/ci/config"
echo "export default {};" > "$R/apps/playwright.config.ts"; echo "a" > "$R/apps/src/app.ts"; echo "post" > "$R/notes.md"
git -C "$R" init -q -b main && git -C "$R" add -A && git -C "$R" commit -q -m base
: > "$PW_LOG"; rm -rf "$W/tmp/cc-e2e.lock"
run_sub() { (cd "$R/apps" && env -u CLAUDECODE PATH="$W/bin:$PATH" TMPDIR="$W/tmp" E2E_LOCK_WAIT=1 E2E_LOCK_TIMEOUT=2 scripts/e2e-deploy.sh > "$W/log" 2>&1); }
run_sub; rc=$?
if [ "$rc" = 0 ] && [ "$(suites)" = 1 ] && grep -q 'E2E_DEPLOY=1' "$PW_LOG"; then ok "run from apps/: the suite runs once in deploy mode"; else bad "run from apps/: the suite runs once in deploy mode (exit $rc: $(tr '\n' ' ' < "$W/log"))"; fi
if [ "$(cat "$R/.git/e2e-status")" = passed ] && grep -q "sha=$(git -C "$R" rev-parse HEAD)" "$R/.git/e2e-stamp"; then ok "the status and the stamp are the repo's .git files"; else bad "the status and the stamp are the repo's .git files ($(tr '\n' ' ' < "$W/log"))"; fi
: > "$PW_LOG"; echo "more" >> "$R/notes.md"; git -C "$R" add -A; git -C "$R" commit -q -m "content outside apps/"; run_sub
if [ "$(suites)" = 0 ]; then ok "a commit outside apps/ is content (CI_SKIP='*'): not run again"; else bad "a commit outside apps/ is content: not run again ($(tr '\n' ' ' < "$W/log"))"; fi
echo "b" >> "$R/apps/src/app.ts"; git -C "$R" add -A; git -C "$R" commit -q -m "code in apps/"; run_sub
if [ "$(suites)" = 1 ]; then ok "a commit in apps/src is code: runs"; else bad "a commit in apps/src is code: runs ($(tr '\n' ' ' < "$W/log"))"; fi

echo
printf '%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
