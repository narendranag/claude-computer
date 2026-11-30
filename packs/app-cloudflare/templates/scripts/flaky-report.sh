#!/usr/bin/env bash
# flaky-report.sh — a test that passed only on retry is flaky, and flaky is broken (docs/TESTING.md, "Speed and
# reliability" 2). Reads Playwright's JSON report and, for each test whose status is `flaky` (it failed, then passed on a
# retry), opens a GitHub issue labelled `flaky`, or comments on the open one for that test, with its file, name, browsers
# and the run's URL. It never raises retries, never fails a test and never changes the run's result: it only reports.
#
# Usage: scripts/flaky-report.sh [RESULTS_JSON]       (default playwright-report/results.json, the JSON reporter's file)
#   RUN_URL        the run's address (CI sets it; else built from GITHUB_SERVER_URL, GITHUB_REPOSITORY and GITHUB_RUN_ID)
#   GH_TOKEN       a token for `gh` with `issues: write` (GITHUB_TOKEN is read too). CI gives this step `github.token`; the
#                  workflow's job holds `issues: write`, which GitHub sets for a whole job, never for one step. Without a
#                  token it does nothing, and says so. So it does on a pull request from a fork: that token cannot write.
#
# One issue per test, titled `Flaky: <file> › <describe blocks> › <test>` and matched on that exact title among the open
# issues labelled `flaky`, so the same test flaky in two browsers is one issue, and a second occurrence is a comment. The
# vitest suite has no such report: it runs with retry: 0 (vitest.config.ts), and its JSON report does not record retries.
#
# Exit codes: 0 reported, or nothing to report, or skipped (no token, a fork) · 1 `gh` or the report failed · 2 usage ·
# 3 jq or gh is missing. The workflow runs it with continue-on-error, so even a failure does not fail the build.
set -euo pipefail

say() { echo "flaky-report: $*"; }
case "${1:-}" in -h | --help) sed -n '2,/^set -/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0 ;; esac
[ $# -le 1 ] || { echo "usage: scripts/flaky-report.sh [RESULTS_JSON]" >&2; exit 2; }
case "${1:-}" in -*) echo "usage: scripts/flaky-report.sh [RESULTS_JSON]" >&2; exit 2 ;; esac
report="${1:-playwright-report/results.json}"

token="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
if [ -z "$token" ]; then
  say "skipped: no GH_TOKEN, so no issue can be opened"
  exit 0
fi
command -v jq > /dev/null || { echo "flaky-report: jq is not installed" >&2; exit 3; }
if [ -n "${GITHUB_EVENT_PATH:-}" ] && [ -f "$GITHUB_EVENT_PATH" ] && jq -e '.pull_request.head.repo.fork == true' "$GITHUB_EVENT_PATH" > /dev/null 2>&1; then
  say "skipped: a pull request from a fork has no write access to issues"
  exit 0
fi
command -v gh > /dev/null || { echo "flaky-report: gh is not installed" >&2; exit 3; }
export GH_TOKEN="$token"

# No report: the E2E step did not get as far as writing one (an earlier step failed). Nothing to say.
[ -f "$report" ] || { say "no $report, nothing to report"; exit 0; }

run="${RUN_URL:-}"
if [ -z "$run" ] && [ -n "${GITHUB_RUN_ID:-}" ]; then
  run="${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-}/actions/runs/$GITHUB_RUN_ID"
fi
[ -n "$run" ] || run="(no run URL)"

# One JSON object per flaky test: file, title (describe blocks and test name), the browsers it was flaky in. Suites nest,
# so walk every one; the file's own suite is named after the file and is left out of the title.
rows="$(jq -c '
  def flaky($p): (.specs[]? as $s | $s.tests[]? | select(.status == "flaky")
      | { file: $s.file, title: (($p + [$s.title]) | join(" › ")), project: (.projectName // "") }),
    (.suites[]? | flaky($p + [.title]));
  [ .suites[]? | flaky([]) ]
  | group_by([.file, .title])[]
  | { file: .[0].file, title: .[0].title, browsers: ([.[].project] | unique | map(select(. != "")) | join(", ")) }
' "$report")" || { echo "flaky-report: cannot read $report" >&2; exit 1; }

[ -n "$rows" ] || { say "no flaky tests"; exit 0; }

open="$(gh issue list --label flaky --state open --limit 200 --json number,title)" || {
  echo "flaky-report: cannot list the open flaky issues" >&2
  exit 1
}

label_made=0
while IFS= read -r row; do
  file="$(jq -r .file <<< "$row")"
  title="$(jq -r .title <<< "$row")"
  browsers="$(jq -r .browsers <<< "$row")"
  id="$file › $title"
  issue_title="Flaky: $id"
  body="$(printf 'This test passed only on retry.\n\n- Test: %s\n- File: %s\n- Browsers: %s\n- Run: %s\n\nFlaky is broken: find the cause and fix it. Do not raise retries.' \
    "$title" "$file" "${browsers:-unknown}" "$run")"
  found="$(jq -r --arg t "$issue_title" '[.[] | select(.title == $t)][0].number // empty' <<< "$open")"
  if [ -n "$found" ]; then
    gh issue comment "$found" --body "$body" > /dev/null
    say "commented on #$found: $id"
  else
    if [ "$label_made" -eq 0 ]; then
      # An existing label is left as it is.
      gh label create flaky --description "A test that passed only on retry" --color FBCA04 > /dev/null 2>&1 || true
      label_made=1
    fi
    gh issue create --label flaky --title "$issue_title" --body "$body" > /dev/null
    say "opened an issue: $id"
  fi
done <<< "$rows"
