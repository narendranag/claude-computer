#!/usr/bin/env bash
# packs/app-cloudflare/tests/flaky-report.sh — templates/scripts/flaky-report.sh, the report of a test that passed only on
# retry, against canned Playwright JSON reports and a stand-in for `gh`.
#
# Usage: ./packs/app-cloudflare/tests/flaky-report.sh
#
# Offline: `gh` is a stub. Each call is written to a file of its own in $GH_DIR: its first line is `call <words>` (`call
# issue list`), then one argument per line. `gh issue list` answers $GH_LIST (default []); `GH_FAIL=1` makes it fail.
# Cases: (1) --help and usage · (2) a test that passed on retry opens an issue labelled flaky, titled from its file and
# name, with its browsers and the run's URL; passes, failures and skips are not flaky; two flaky tests, two issues · (3) the
# same test again: a comment on the open issue, no second issue; a similar title is not the same test · (4) nothing to do:
# no flaky test, no report · (5) it does nothing, and says so, without a token and on a fork's pull request · (6) a failing
# `gh` or an unreadable report exits 1 · (7) the run URL from the environment
#
# Exit codes: 0 every case passed · 1 a case failed
# SC2015: `ok` and `bad` never fail.
# shellcheck disable=SC2015
set -uo pipefail

cd "$(dirname "$0")/../../.." || exit 1
ROOT_DIR="$PWD"
SCRIPT="$ROOT_DIR/packs/app-cloudflare/templates/scripts/flaky-report.sh"
[ -x "$SCRIPT" ] || { echo "flaky-report.sh: $SCRIPT is missing or not executable" >&2; exit 1; }
command -v jq > /dev/null || { echo "jq is required (the script reads the report with it)" >&2; exit 1; }

W="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-flaky-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$W"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
has_line() { if grep -qxF -- "$2" "$1"; then ok "$3"; else bad "$3: no line '$2' in $(tr '\n' '|' < "$1")"; fi; }
has_text() { if grep -qF -- "$2" "$1"; then ok "$3"; else bad "$3: no '$2' in $(tr '\n' '|' < "$1")"; fi; }

export GH_DIR="$W/gh"
mkdir -p "$W/bin"
cat > "$W/bin/gh" <<'EOF2'
#!/bin/sh
n=$(ls "$GH_DIR" | wc -l | tr -d ' ')
f="$GH_DIR/$(printf '%03d' "$n")"
{ echo "call $1 $2"; for a in "$@"; do printf '%s\n' "$a"; done; } > "$f"
if [ "$1 $2" = "issue list" ]; then
  [ -z "${GH_FAIL:-}" ] || { echo "gh: HTTP 403" >&2; exit 1; }
  cat "${GH_LIST:-/dev/null}" 2>/dev/null || echo '[]'
fi
exit 0
EOF2
chmod +x "$W/bin/gh"

# Playwright's JSON report (reporter: json). One file's suite holds a describe block and a top-level test.
#   critical.spec.ts › sign in › rejects a wrong code @critical   flaky in chromium (failed, then passed on retry)
#   critical.spec.ts › sign in › accepts the right code @critical expected
#   critical.spec.ts › home loads @critical                        unexpected (failed on both tries)
#   critical.spec.ts › old behaviour                               skipped
spec() { # spec TITLE STATUS PROJECT…: a spec with one test per project
  local title="$1" status="$2" p out="" sep=""; shift 2
  for p in "$@"; do
    out="$out$sep{\"projectName\":\"$p\",\"status\":\"$status\",\"results\":[{\"retry\":0,\"status\":\"failed\"},{\"retry\":1,\"status\":\"passed\"}]}"; sep=","
  done
  printf '{"title":"%s","file":"critical.spec.ts","ok":true,"tests":[%s]}' "$title" "$out"
}
report() { # report SPECS-IN-DESCRIBE SPECS-AT-TOP
  printf '{"config":{},"suites":[{"title":"critical.spec.ts","file":"critical.spec.ts","specs":[%s],"suites":[{"title":"sign in","file":"critical.spec.ts","specs":[%s]}]}],"stats":{}}\n' "$2" "$1"
}
mkdir -p "$W/in"
OK_SPEC='{"file":"critical.spec.ts","title":"accepts the right code @critical","ok":true,"tests":[{"projectName":"chromium","status":"expected","results":[{"retry":0,"status":"passed"}]}]}'
BAD_SPEC='{"file":"critical.spec.ts","title":"home loads @critical","ok":false,"tests":[{"projectName":"chromium","status":"unexpected","results":[{"retry":0,"status":"failed"},{"retry":1,"status":"failed"}]}]}'
SKIP_SPEC='{"file":"critical.spec.ts","title":"old behaviour","ok":true,"tests":[{"projectName":"chromium","status":"skipped","results":[{"retry":0,"status":"skipped"}]}]}'
FLAKY="$(spec 'rejects a wrong code @critical' flaky chromium)"
report "$FLAKY,$OK_SPEC" "$BAD_SPEC,$SKIP_SPEC" > "$W/in/one.json"
report "$(spec 'rejects a wrong code @critical' flaky chromium webkit)" "" > "$W/in/two-browsers.json"
report "$FLAKY,$OK_SPEC" "$(spec 'home loads @critical' flaky webkit)" > "$W/in/two-tests.json"
report "$OK_SPEC" "$BAD_SPEC,$SKIP_SPEC" > "$W/in/none.json"
printf 'this is not json\n' > "$W/in/broken.json"
TITLE='Flaky: critical.spec.ts › sign in › rejects a wrong code @critical'
printf '[{"number":12,"title":"%s"},{"number":13,"title":"Flaky: some other test"}]\n' "$TITLE" > "$W/in/open-12.json"
printf '[{"number":14,"title":"Flaky: critical.spec.ts › sign in › rejects a wrong code"}]\n' > "$W/in/similar.json"
printf '{"pull_request":{"head":{"repo":{"fork":true}}}}\n' > "$W/in/event-fork.json"
printf '{"pull_request":{"head":{"repo":{"fork":false}}}}\n' > "$W/in/event-same.json"

# run REPORT [args…]: the script in a folder of its own, with a token and a run URL; stdout and stderr in $W/log.
run() {
  local rep="$1"; shift
  rm -rf "$GH_DIR"; mkdir -p "$GH_DIR"
  (cd "$W" && env -u GH_TOKEN -u GITHUB_TOKEN -u GITHUB_EVENT_PATH -u RUN_URL GH_TOKEN="${TOKEN-t0ken}" RUN_URL="${RUN-https://example.com/acme/app/actions/runs/101}" \
    PATH="$W/bin:$PATH" "$SCRIPT" "$rep" "$@" > "$W/log" 2>&1)
}
calls() { find "$GH_DIR" -type f | wc -l | tr -d ' '; }
kind() { grep -l "^call $1\$" "$GH_DIR"/* 2> /dev/null | wc -l | tr -d ' '; }
first() { grep -l "^call $1\$" "$GH_DIR"/* 2> /dev/null | head -1; }

echo "(1) --help and usage"
run "$W/in/one.json" --help; rc=$?
is "$rc" "2" "an extra argument exits 2"
(cd "$W" && "$SCRIPT" --help > "$W/log" 2>&1); rc=$?
is "$rc" "0" "--help exits 0"
has_text "$W/log" "Usage: scripts/flaky-report.sh [RESULTS_JSON]" "and prints the usage"
has_text "$W/log" "issues: write" "and says what permission it needs"

echo "(2) a test that passed on retry opens an issue"
run "$W/in/one.json"; rc=$?
is "$rc" "0" "exit 0"
is "$(kind 'issue create')" "1" "one issue opened: not for the passing, failing or skipped tests"
f="$(first 'issue create')"
has_line "$f" "$TITLE" "titled Flaky: <file> › <describe> › <test>"
has_line "$f" "flaky" "labelled flaky"
has_text "$f" "- Browsers: chromium" "the body names the browser"
has_text "$f" "- Run: https://example.com/acme/app/actions/runs/101" "and the run's URL"
has_text "$f" "Do not raise retries" "and says not to raise retries"
is "$(kind 'label create')" "1" "the label is made first, once"
has_text "$W/log" "opened an issue: critical.spec.ts › sign in › rejects a wrong code @critical" "it says what it opened"
run "$W/in/two-browsers.json"
is "$(kind 'issue create')" "1" "the same test flaky in two browsers is one issue"
has_text "$(first 'issue create')" "- Browsers: chromium, webkit" "naming both browsers"
run "$W/in/two-tests.json"
is "$(kind 'issue create')" "2" "two flaky tests, two issues"
is "$(grep -l '^Flaky: critical.spec.ts › home loads @critical$' "$GH_DIR"/* | wc -l | tr -d ' ')" "1" "a top-level test is titled without a describe block"

echo "(3) the same test again"
GH_LIST="$W/in/open-12.json" run "$W/in/one.json"; rc=$?
is "$rc" "0" "exit 0"
is "$(kind 'issue create')" "0" "no second issue"
is "$(kind 'issue comment')" "1" "a comment instead"
f="$(first 'issue comment')"
has_line "$f" "12" "on the open issue's number"
has_text "$f" "- Run: https://example.com/acme/app/actions/runs/101" "carrying this run's URL"
has_text "$W/log" "commented on #12" "it says so"
GH_LIST="$W/in/similar.json" run "$W/in/one.json"
is "$(kind 'issue create')" "1" "an open issue with a similar title is not the same test: a new issue"
is "$(kind 'issue comment')" "0" "and no comment on it"
has_line "$(first 'issue list')" "--label" "the open issues are listed by label"
has_line "$(first 'issue list')" "flaky" "flaky"

echo "(4) nothing to report"
run "$W/in/none.json"; rc=$?
is "$rc" "0" "no flaky test: exit 0"
has_text "$W/log" "no flaky tests" "and it says so"
is "$(calls)" "0" "and gh was not called"
run "$W/nonesuch.json"; rc=$?
is "$rc" "0" "no report: exit 0"
has_text "$W/log" "no $W/nonesuch.json, nothing to report" "and it says so"
is "$(calls)" "0" "and gh was not called"

echo "(5) no token, a fork"
TOKEN='' run "$W/in/one.json"; rc=$?
is "$rc" "0" "no token: exit 0"
has_text "$W/log" "flaky-report: skipped: no GH_TOKEN" "and it says it skipped"
is "$(calls)" "0" "and gh was not called"
rm -rf "$GH_DIR"; mkdir -p "$GH_DIR"
(cd "$W" && env -u GH_TOKEN GITHUB_TOKEN=t0ken GITHUB_EVENT_PATH="$W/in/event-fork.json" PATH="$W/bin:$PATH" "$SCRIPT" "$W/in/one.json" > "$W/log" 2>&1); rc=$?
is "$rc" "0" "a fork's pull request: exit 0"
has_text "$W/log" "flaky-report: skipped: a pull request from a fork has no write access" "and it says it skipped"
is "$(calls)" "0" "and gh was not called (GITHUB_TOKEN counts as a token)"
rm -rf "$GH_DIR"; mkdir -p "$GH_DIR"
(cd "$W" && env -u GH_TOKEN GITHUB_TOKEN=t0ken GITHUB_EVENT_PATH="$W/in/event-same.json" PATH="$W/bin:$PATH" "$SCRIPT" "$W/in/one.json" > "$W/log" 2>&1); rc=$?
is "$rc" "0" "a pull request from the same repository: exit 0"
is "$(kind 'issue create')" "1" "and the issue is opened"

echo "(6) failures"
GH_FAIL=1 run "$W/in/one.json"; rc=$?
is "$rc" "1" "gh failing to list: exit 1"
has_text "$W/log" "flaky-report: cannot list the open flaky issues" "and it says what failed"
is "$(kind 'issue create')" "0" "and nothing was opened on a guess"
run "$W/in/broken.json"; rc=$?
is "$rc" "1" "an unreadable report: exit 1"
has_text "$W/log" "cannot read $W/in/broken.json" "and it says which"

echo "(7) the run's URL"
rm -rf "$GH_DIR"; mkdir -p "$GH_DIR"
(cd "$W" && env -u RUN_URL GH_TOKEN=t0ken GITHUB_SERVER_URL=https://example.com GITHUB_REPOSITORY=acme/app GITHUB_RUN_ID=777 PATH="$W/bin:$PATH" "$SCRIPT" "$W/in/one.json" > "$W/log" 2>&1)
has_text "$(first 'issue create')" "- Run: https://example.com/acme/app/actions/runs/777" "built from GITHUB_SERVER_URL, GITHUB_REPOSITORY and GITHUB_RUN_ID"

echo
printf '%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
