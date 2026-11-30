#!/usr/bin/env bash
# tests/ci-check.sh — bin/ci-check against a stub `gh`, a local web server for the health URLs and throwaway
# brains. Nothing leaves the machine and nothing real is read.
#
# Usage: ./tests/ci-check.sh
#
# Cases: (1) --help and usage errors · (2) a full run with a planted problem in each check: the whole output
# word for word, then --json, the summary and the exit code · (3) dependabot, flaky and e2e-skipped on their
# own: ok, problem, not checked, and the day boundaries (14 days for a bot PR, 7 for a flaky issue) · (4)
# actions-minutes: net billed, the allowance (over, exactly at, under, none set), no billing scope, a bad
# setting · (5) a clean run and --notify · (6) the cache, --no-cache, and that nothing but reads reaches gh ·
# (7) a broken brains.toml, no repos, gh missing
#
# The clock is CI_CHECK_NOW (2026-12-15T12:00:00Z); `gh` is a script in $WORK/stubs that answers from the
# folder $GH_FIX names and logs every call, so a case can swap what GitHub says.
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
# SC2015: `ok` and `bad` never fail, so A && ok || bad is if-then-else here.
# SC2016: the stub bodies are written out as is and run later.
# shellcheck disable=SC2015,SC2016
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
for t in uv jq python3 git; do
  command -v "$t" > /dev/null 2>&1 || { echo "tests/ci-check.sh: needs $t" >&2; exit 1; }
done

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-ci-check-test.XXXXXX")" && pwd -P)"
. tests/home.sh
CC_STATE="$WORK/state"
HOME="$WORK/home"
export CC_STATE HOME
mkdir -p "$HOME" "$CC_STATE"
unset XDG_STATE_HOME CC_NOTIFY_FROM http_proxy https_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY
export NO_PROXY=127.0.0.1 CC_NOTIFY_BANNER=off
SERVER_PID=""
trap '[ -z "$SERVER_PID" ] || kill "$SERVER_PID" 2> /dev/null; rm -rf "$WORK" "$CC_HOME"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
banner() { printf '\n%s\n' "== $1"; }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
check_exit() { if [ "$1" = "$2" ]; then ok "exit $2"; else bad "exit: want $1, got $2 ($(head -c 400 "$OUT" 2> /dev/null) $(head -c 300 "$ERR" 2> /dev/null))"; fi; }
says() { if grep -qxF -- "$1" "$OUT"; then ok "says: $1"; else bad "no line '$1' in: $(head -c 900 "$OUT")"; fi; }
lacks() { if grep -qF -- "$1" "$OUT"; then bad "has '$1'"; else ok "no: $1"; fi; }
errs() { if grep -qF -- "$1" "$ERR"; then ok "stderr says: $1"; else bad "no '$1' on stderr: $(head -c 400 "$ERR")"; fi; }

export CI_CHECK_NOW="2026-12-15T12:00:00Z"
OUT="$WORK/out.txt"
ERR="$WORK/err.txt"
run() { "$TOOL" "$@" > "$OUT" 2> "$ERR"; }
TOOL="$ROOT/bin/ci-check"

# ---- the stub gh ---------------------------------------------------------------
mkdir -p "$WORK/stubs"
cat > "$WORK/stubs/gh" <<'EOF'
#!/bin/bash
# The fixture folder is $GH_FIX. Each call is logged; GitHub's answers are files:
#   user.json · alerts/<owner>__<repo>.json (.err: an error) · prs/… · issues/… · billing.json (billing.err)
echo "$*" >> "$GH_FIX/calls.log"
if [ -f "$GH_FIX/fail-all" ]; then echo "gh: To get started with GitHub CLI, please run:  gh auth login" >&2; exit 4; fi
answer() { # answer <base>: <base>.err is an error, <base>.json the answer, else an empty list
  if [ -f "$1.err" ]; then cat "$1.err" >&2; exit 1; fi
  if [ -f "$1.json" ]; then cat "$1.json"; else echo '[]'; fi
}
slug_file() { printf '%s' "${1//\//__}"; }
case "$1 $2" in
  "api user") cat "$GH_FIX/user.json" ;;
  "api repos/"*)
    s="${2#repos/}"
    case "$s" in
      */dependabot/alerts\?state=open\&severity=high,critical\&per_page=100) answer "$GH_FIX/alerts/$(slug_file "${s%%/dependabot*}")" ;;
      *) echo "stub gh: unexpected $*" >&2; exit 1 ;;
    esac ;;
  "api /users/octo/settings/billing/usage?year=2026&month=12") answer "$GH_FIX/billing" ;;
  "pr list")
    [ "$3 $5 $6 $7 $8 $9" = "--repo --author app/dependabot --state open --limit" ] || { echo "stub gh: unexpected $*" >&2; exit 1; }
    answer "$GH_FIX/prs/$(slug_file "$4")" ;;
  "issue list")
    [ "$3 $5 $6 $7 $8" = "--repo --label flaky --state open" ] || { echo "stub gh: unexpected $*" >&2; exit 1; }
    answer "$GH_FIX/issues/$(slug_file "$4")" ;;
  *) echo "stub gh: unexpected $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$WORK/stubs/gh"
PATH="$WORK/stubs:$PATH"
export PATH

# ---- the web server for the health URLs --------------------------------------
mkdir -p "$WORK/www/app1/api" "$WORK/www/app2/api" "$WORK/www/app3/api" "$WORK/www/app5/api"
cat > "$WORK/serve.py" <<'EOF'
import http.server, os, sys

os.chdir(sys.argv[1])


class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Quiet)
with open(sys.argv[2], "w") as f:
    f.write(str(srv.server_address[1]))
srv.serve_forever()
EOF
python3 "$WORK/serve.py" "$WORK/www" "$WORK/port" &
SERVER_PID=$!
i=0
while [ ! -s "$WORK/port" ] && [ "$i" -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
PORT="$(cat "$WORK/port" 2> /dev/null)"
[ -n "$PORT" ] || { echo "tests/ci-check.sh: the test web server did not start" >&2; exit 1; }
printf '{"ok":true,"version":"1.4.0","e2e":"skipped"}\n' > "$WORK/www/app1/api/health"
printf '{"ok":true,"version":"2.0.0"}\n' > "$WORK/www/app2/api/health"
printf 'not json at all\n' > "$WORK/www/app5/api/health"
# app3 has no file: the server answers 404

# ---- the world: brains, repos, instance.toml -------------------------------------
mkrepo() { git init -q "$1" && { [ -z "${2:-}" ] || git -C "$1" remote add origin "$2"; }; }
B="$WORK/brains"
mkdir -p "$B/app3" "$B/plain"
mkrepo "$B/app1" "https://github.com/example/app1.git"
mkrepo "$B/app2" "git@github.com:example/app2.git"
mkrepo "$B/notes"
mkrepo "$CC_HOME" "ssh://git@github.com/example/instance"
write_brains() { # write_brains <health1> <health2> <health3>: "" leaves the key out
  {
    printf '[[brain]]\nname = "app1"\npath = "%s/app1"\n' "$B"; [ -z "$1" ] || printf 'health = "%s"\n' "$1"
    printf '\n[[brain]]\nname = "app2"\npath = "%s/app2"\n' "$B"; [ -z "$2" ] || printf 'health = "%s"\n' "$2"
    printf '\n[[brain]]\nname = "app3"\npath = "%s/app3"\n' "$B"; [ -z "$3" ] || printf 'health = "%s"\n' "$3"
    printf '\n[[brain]]\nname = "notes"\npath = "%s/notes"\n' "$B"
    printf '\n[[brain]]\nname = "plain"\npath = "%s/plain"\n' "$B"
  } > "$CC_HOME/brains.toml"
}
URL="http://127.0.0.1:$PORT"
write_brains "$URL/app1/api/health" "$URL/app2/api/health" "$URL/app3/api/health"
set_instance() { printf '[instance]\nschema = 1\n%s' "${1:-}" > "$CC_HOME/instance.toml"; }
set_instance

# ---- the fixtures: what GitHub says ------------------------------------------
GH="$WORK/gh-main"
mkdir -p "$GH/alerts" "$GH/prs" "$GH/issues"
printf '{"login":"octo"}\n' > "$GH/user.json"
cat > "$GH/alerts/example__app1.json" <<'EOF'
[
  {"number": 1, "security_vulnerability": {"severity": "critical"}},
  {"number": 2, "security_vulnerability": {"severity": "high"}},
  {"number": 3, "security_vulnerability": {"severity": "high"}}
]
EOF
printf 'gh: Dependabot alerts are disabled for this repository. (HTTP 403)\n' > "$GH/alerts/example__app2.err"
cat > "$GH/prs/example__app1.json" <<'EOF'
[
  {"number": 7, "title": "Bump foo", "createdAt": "2026-11-20T12:00:00Z", "url": "https://github.com/example/app1/pull/7"},
  {"number": 8, "title": "Bump baz", "createdAt": "2026-12-10T12:00:00Z", "url": "https://github.com/example/app1/pull/8"},
  {"number": 9, "title": "Bump qux", "createdAt": "2026-12-01T12:00:00Z", "url": "https://github.com/example/app1/pull/9"},
  {"number": 11, "title": "Bump bar", "createdAt": "2026-11-30T11:00:00Z", "url": "https://github.com/example/app1/pull/11"}
]
EOF
cat > "$GH/issues/example__app1.json" <<'EOF'
[
  {"number": 3, "title": "Flaky: login e2e", "createdAt": "2026-11-23T12:00:00Z", "url": "https://github.com/example/app1/issues/3"},
  {"number": 4, "title": "Flaky: upload", "createdAt": "2026-12-12T12:00:00Z", "url": "https://github.com/example/app1/issues/4"},
  {"number": 5, "title": "Flaky: seven days", "createdAt": "2026-12-08T12:00:00Z", "url": "https://github.com/example/app1/issues/5"},
  {"number": 6, "title": "Flaky: eight days", "createdAt": "2026-12-07T12:00:00Z", "url": "https://github.com/example/app1/issues/6"}
]
EOF
printf 'GraphQL: the repository has disabled issues (HTTP 410)\n' > "$GH/issues/example__instance.err"
# billing: 470 minutes in three repos, nothing billed; a copy of it with 40 cents billed
cat > "$GH/billing.json" <<'EOF'
{"usageItems": [
  {"product": "actions", "repositoryName": "app1", "unitType": "Minutes", "quantity": 120, "grossAmount": 0.96, "discountAmount": 0.96, "netAmount": 0},
  {"product": "actions", "repositoryName": "app2", "unitType": "Minutes", "quantity": 300, "grossAmount": 2.4, "discountAmount": 2.4, "netAmount": 0},
  {"product": "actions", "repositoryName": "other", "unitType": "Minutes", "quantity": 50, "grossAmount": 0.4, "discountAmount": 0.4, "netAmount": 0},
  {"product": "copilot", "repositoryName": "app1", "unitType": "Requests", "quantity": 9000, "grossAmount": 90, "discountAmount": 0, "netAmount": 90}
]}
EOF
sed 's/"quantity": 50, "grossAmount": 0.4, "discountAmount": 0.4, "netAmount": 0/"quantity": 50, "grossAmount": 0.4, "discountAmount": 0, "netAmount": 0.4/' "$GH/billing.json" > "$WORK/billing-net.json"
export GH_FIX="$GH"
cp "$GH/billing.json" "$WORK/billing-free.json"

# a second world where GitHub has nothing to say: no alerts, no PRs, no issues, nothing billed
GHC="$WORK/gh-clean"
mkdir -p "$GHC/alerts" "$GHC/prs" "$GHC/issues"
cp "$GH/user.json" "$GHC/user.json"
printf '{"usageItems": []}\n' > "$GHC/billing.json"

# ---- (1) help and usage ----------------------------------------------------------
banner "(1) help and usage"
run --help
check_exit 0 $?
says "ci-check — is CI healthy in your repos? Dependabot, flaky tests, deploys with E2E skipped, Actions minutes."
grep -q '^Usage:' "$OUT" && grep -q '^Exit codes:' "$OUT" && ok "--help has Usage and Exit codes" || bad "--help lacks Usage or Exit codes"
run --no-such-flag
check_exit 2 $?
errs "usage:"
run --only dependabot,nonsense
check_exit 2 $?
errs "--only takes dependabot,flaky,e2e-skipped,actions-minutes"

# ---- (2) a full run, a problem in each of three checks ---------------------------
banner "(2) a full run"
run --no-cache
check_exit 1 $?
cat > "$WORK/want-main.txt" <<EOF
repos: example/app1, example/app2, example/instance (3 brains have no GitHub repo)

dependabot: problem — 3 repos; alerts read in 2, off in 1; 1 with high or critical alerts; 2 Dependabot PRs older than 14 days
  - example/app1: 1 critical, 2 high Dependabot alerts open
  - example/app1#7: Dependabot PR open 25 days: Bump foo https://github.com/example/app1/pull/7
  - example/app1#11: Dependabot PR open 15 days: Bump bar https://github.com/example/app1/pull/11
  ? example/app2: Dependabot alerts are off or not readable (HTTP 403)
flaky: problem — 3 repos; issues read in 2, not read in 1; 2 flaky issues older than 7 days
  - example/app1#3: flaky for 22 days: Flaky: login e2e https://github.com/example/app1/issues/3
  - example/app1#6: flaky for 8 days: Flaky: eight days https://github.com/example/app1/issues/6
  ? example/instance: could not read its issues
e2e-skipped: problem — 2 of 3 apps read; 1 deployed with E2E skipped
  - app1: production was deployed with E2E skipped, version 1.4.0
  ? app3: health not read (HTTP 404)
actions-minutes: ok — December: 470 min in 3 repos, net billed \$0.00, no allowance set
  ? top repos: app2 300 min, app1 120 min, other 50 min

ci-check: 3 problem, 1 ok, 0 not checked
EOF
if diff "$WORK/want-main.txt" "$OUT" > "$WORK/diff.txt"; then ok "the whole output, word for word"; else bad "output differs: $(head -c 1500 "$WORK/diff.txt")"; fi

run --no-cache --json
check_exit 1 $?
is "$(jq -c '[.checks[] | [.check, .status]]' "$OUT")" '[["dependabot","problem"],["flaky","problem"],["e2e-skipped","problem"],["actions-minutes","ok"]]' "--json: each check and its status"
is "$(jq -c '.repos' "$OUT")" '["example/app1","example/app2","example/instance"]' "--json: the repos"
is "$(jq -c '.checks[0].items' "$OUT")" '["example/app1: 1 critical, 2 high Dependabot alerts open","example/app1#7: Dependabot PR open 25 days: Bump foo https://github.com/example/app1/pull/7","example/app1#11: Dependabot PR open 15 days: Bump bar https://github.com/example/app1/pull/11"]' "--json: the dependabot problems"
is "$(jq -c '.checks[0].notes' "$OUT")" '["example/app2: Dependabot alerts are off or not readable (HTTP 403)"]' "--json: the dependabot notes"
is "$(jq -c '[.problem, .ok, .not_checked]' "$OUT")" '[3,1,0]' "--json: the totals"

f="$CC_STATE/summary/ci-check.json"
[ -f "$f" ] && ok "summary/ci-check.json is written" || bad "no summary written"
is "$(jq -c '[.schema, .name, .fresh_for, .errors]' "$f")" '["summary/1","ci-check",86400,[]]' "the summary's schema, name, freshness and no errors"
is "$(jq -cS '.counts' "$f")" '{"not_checked":0,"ok":1,"problem":3,"repos":3}' "the summary's counts"

# ---- (3) the checks on their own ----------------------------------------------------
banner "(3) dependabot"
run --no-cache --only dependabot
check_exit 1 $?
rm -f "$CC_STATE/summary/ci-check.json"
run --no-cache --only dependabot
[ -f "$CC_STATE/summary/ci-check.json" ] && bad "a partial run wrote a summary" || ok "a run of some checks writes no summary"
export GH_FIX="$GHC"
run --no-cache --only dependabot
check_exit 0 $?
says "dependabot: ok — 3 repos; alerts read in 3, off in 0; 0 with high or critical alerts; 0 Dependabot PRs older than 14 days"
# exactly 14 days is not older than 14 days; 15 is
printf '[{"number": 1, "title": "t", "createdAt": "2026-12-01T12:00:00Z", "url": "u"}]\n' > "$GHC/prs/example__app1.json"
run --no-cache --only dependabot
check_exit 0 $?
lacks "example/app1#1"
printf '[{"number": 1, "title": "t", "createdAt": "2026-12-01T11:59:59Z", "url": "u"}]\n' > "$GHC/prs/example__app1.json"
run --no-cache --only dependabot
check_exit 1 $?
says "  - example/app1#1: Dependabot PR open 14 days: t u"
rm -f "$GHC/prs/example__app1.json"
# an alert that is neither high nor critical is not listed
printf '[{"number": 1, "security_vulnerability": {"severity": "medium"}}]\n' > "$GHC/alerts/example__app1.json"
run --no-cache --only dependabot
check_exit 0 $?
says "dependabot: ok — 3 repos; alerts read in 3, off in 0; 0 with high or critical alerts; 0 Dependabot PRs older than 14 days"
rm -f "$GHC/alerts/example__app1.json"
# a bot PR list that cannot be read is said, and is not a pass
printf 'gh: boom (HTTP 502)\n' > "$GHC/prs/example__app2.err"
run --no-cache --only dependabot
says "  ? example/app2: could not read its Dependabot PRs"
rm -f "$GHC/prs/example__app2.err"
# every repo's alerts off: nothing was checked
for r in app1 app2 instance; do printf 'gh: Dependabot alerts are disabled for this repository. (HTTP 403)\n' > "$GHC/alerts/example__$r.err"; done
run --no-cache --only dependabot
check_exit 0 $?
says "dependabot: not checked — no repo's alerts could be read (off, no access, or gh signed out)"
rm -f "$GHC"/alerts/*.err
# gh signed out: nothing was checked either
touch "$GHC/fail-all"
run --no-cache --only dependabot
check_exit 0 $?
says "dependabot: not checked — no repo's alerts could be read (off, no access, or gh signed out)"

banner "(3) flaky"
export GH_FIX="$GHC"
rm -f "$GHC/fail-all"
run --no-cache --only flaky
check_exit 0 $?
says "flaky: ok — 3 repos; issues read in 3, not read in 0; 0 flaky issues older than 7 days"
printf '[{"number": 5, "title": "x", "createdAt": "2026-12-08T12:00:00Z", "url": "u"}]\n' > "$GHC/issues/example__app1.json"
run --no-cache --only flaky
check_exit 0 $?
lacks "example/app1#5"
printf '[{"number": 5, "title": "x", "createdAt": "2026-12-08T11:59:59Z", "url": "u"}]\n' > "$GHC/issues/example__app1.json"
run --no-cache --only flaky
check_exit 1 $?
says "  - example/app1#5: flaky for 7 days: x u"
says "flaky: problem — 3 repos; issues read in 3, not read in 0; 1 flaky issue older than 7 days"
rm -f "$GHC/issues/example__app1.json"
touch "$GHC/fail-all"
run --no-cache --only flaky
check_exit 0 $?
says "flaky: not checked — no repo's issues could be read"
rm -f "$GHC/fail-all"

banner "(3) e2e-skipped"
run --no-cache --only e2e-skipped
check_exit 1 $?
says "e2e-skipped: problem — 2 of 3 apps read; 1 deployed with E2E skipped"
write_brains "" "$URL/app2/api/health" ""
run --no-cache --only e2e-skipped
check_exit 0 $?
says "e2e-skipped: ok — 1 of 1 app read; 0 deployed with E2E skipped"
lacks "  ?"
write_brains "" "" ""
run --no-cache --only e2e-skipped
check_exit 0 $?
says "e2e-skipped: not checked — no brain in brains.toml has a health URL"
write_brains "$URL/app3/api/health" "$URL/app5/api/health" "http://127.0.0.1:1/api/health"
run --no-cache --only e2e-skipped
check_exit 0 $?
says "e2e-skipped: not checked — no health URL could be read"
write_brains "$URL/app1/api/health" "$URL/app5/api/health" ""
run --no-cache --only e2e-skipped
says "  ? app2: health not read (not JSON)"
write_brains "$URL/app1/api/health" "$URL/app2/api/health" "$URL/app3/api/health"
# a field with another value is nothing to report
printf '{"ok":true,"version":"1.4.1","e2e":"full"}\n' > "$WORK/www/app1/api/health"
run --no-cache --only e2e-skipped
check_exit 0 $?
says "e2e-skipped: ok — 2 of 3 apps read; 0 deployed with E2E skipped"
printf '{"ok":true,"version":"1.4.0","e2e":"skipped"}\n' > "$WORK/www/app1/api/health"

# ---- (4) actions-minutes ----------------------------------------------------------
banner "(4) actions-minutes"
export GH_FIX="$GH"
run --no-cache --only actions-minutes
check_exit 0 $?
says "actions-minutes: ok — December: 470 min in 3 repos, net billed \$0.00, no allowance set"
cp "$WORK/billing-net.json" "$GH/billing.json"
run --no-cache --only actions-minutes
check_exit 1 $?
says "actions-minutes: problem — December: 470 min in 3 repos, net billed \$0.40, no allowance set"
says "  - billed: \$0.40 net this month"
cp "$WORK/billing-free.json" "$GH/billing.json"
set_instance '
[ci-check]
actions_minutes_allowance = 1000
'
run --no-cache --only actions-minutes
check_exit 0 $?
says "actions-minutes: ok — December: 470 min in 3 repos, net billed \$0.00, allowance 1000 min"
set_instance '
[ci-check]
actions_minutes_allowance = 470
'
run --no-cache --only actions-minutes
check_exit 0 $?
says "actions-minutes: ok — December: 470 min in 3 repos, net billed \$0.00, allowance 470 min"
set_instance '
[ci-check]
actions_minutes_allowance = 469
'
run --no-cache --only actions-minutes
check_exit 1 $?
says "actions-minutes: problem — December: 470 min in 3 repos, net billed \$0.00, allowance 469 min"
says "  - allowance: 470 min used of 469 min (100%)"
set_instance '
[ci-check]
actions_minutes_allowance = 300
'
run --no-cache --only actions-minutes
says "  - allowance: 470 min used of 300 min (157%)"
set_instance '
[ci-check]
actions_minutes_allowance = "lots"
'
run --no-cache --only actions-minutes
check_exit 5 $?
errs "instance.toml: [ci-check] actions_minutes_allowance must be a number of minutes"
set_instance '
[ci-check]
actions_minutes_allowance = -5
'
run --no-cache --only actions-minutes
check_exit 5 $?
set_instance
# the billing scope is the person's to grant: not checked, with the command
printf 'gh: This API operation needs the "user" scope. To request it, run:  gh auth refresh -s user (HTTP 403)\n' > "$GH/billing.err"
run --no-cache --only actions-minutes
check_exit 0 $?
says 'actions-minutes: not checked — billing usage needs a gh scope you grant yourself: run `gh auth refresh -s user`'
printf 'gh: Not Found (HTTP 404)\n' > "$GH/billing.err"
run --no-cache --only actions-minutes
says 'actions-minutes: not checked — billing usage needs a gh scope you grant yourself: run `gh auth refresh -s user`'
printf 'gh: Bad gateway (HTTP 502)\n' > "$GH/billing.err"
run --no-cache --only actions-minutes
says 'actions-minutes: not checked — billing usage could not be read: gh: Bad gateway (HTTP 502)'
rm -f "$GH/billing.err"
# no usage at all this month is a number, not an absence
export GH_FIX="$GHC"
run --no-cache --only actions-minutes
check_exit 0 $?
says "actions-minutes: ok — December: 0 min in 0 repos, net billed \$0.00, no allowance set"
# not signed in: the login cannot be read
touch "$GHC/fail-all"
run --no-cache --only actions-minutes
check_exit 0 $?
says "actions-minutes: not checked — your GitHub login could not be read: gh: To get started with GitHub CLI, please run:  gh auth login"
rm -f "$GHC/fail-all"

# ---- (5) a clean run, and --notify ---------------------------------------------------
banner "(5) clean run, notify"
printf '{"ok":true,"version":"2.0.0"}\n' > "$WORK/www/app1/api/health"
run --no-cache --notify
check_exit 0 $?
says "ci-check: 0 problem, 4 ok, 0 not checked"
[ -f "$CC_STATE/notify.jsonl" ] && bad "a clean run notified" || ok "a clean run sends nothing"
printf '{"ok":true,"version":"1.4.0","e2e":"skipped"}\n' > "$WORK/www/app1/api/health"
export GH_FIX="$GH"
run --no-cache --notify
check_exit 1 $?
is "$(wc -l < "$CC_STATE/notify.jsonl" | tr -d ' ')" 1 "one notify line for the whole run"
is "$(jq -r '.text' "$CC_STATE/notify.jsonl")" "ci-check: 3 checks have problems (dependabot, flaky, e2e-skipped)" "its text"
is "$(jq -r '.from' "$CC_STATE/notify.jsonl")" "ci-check" "its sender"
is "$(jq -r '.urgent' "$CC_STATE/notify.jsonl")" "false" "it is not urgent"
run --no-cache
is "$(wc -l < "$CC_STATE/notify.jsonl" | tr -d ' ')" 1 "without --notify nothing more is sent"

# ---- (6) the cache and read-only ---------------------------------------------------
banner "(6) cache and read-only"
rm -f "$CC_STATE/ci-check-cache.json" "$GH/calls.log"
run
a="$(grep -c '^api repos/example/app1/dependabot' "$GH/calls.log")"
is "$a" 1 "the first run asks GitHub once for a repo's alerts"
run
is "$(grep -c '^api repos/example/app1/dependabot' "$GH/calls.log")" 1 "a second run uses the cache"
CI_CHECK_NOW="2026-12-15T14:00:00Z" run
is "$(grep -c '^api repos/example/app1/dependabot' "$GH/calls.log")" 1 "two hours later it still does"
CI_CHECK_NOW="2026-12-15T16:00:01Z" run
is "$(grep -c '^api repos/example/app1/dependabot' "$GH/calls.log")" 2 "past three hours it asks again"
run --no-cache
is "$(grep -c '^api repos/example/app1/dependabot' "$GH/calls.log")" 3 "--no-cache asks again"
# an error is never kept
rm -f "$CC_STATE/ci-check-cache.json" "$GH/calls.log"
printf 'gh: Bad gateway (HTTP 502)\n' > "$GH/billing.err"
run --only actions-minutes
rm -f "$GH/billing.err"
run --only actions-minutes
says "actions-minutes: ok — December: 470 min in 3 repos, net billed \$0.00, no allowance set"
# every call is a read
rm -f "$CC_STATE/ci-check-cache.json" "$GH/calls.log"
run
is "$(grep -cvE '^(api (user|repos/[^ ]+|/users/[^ ]+)|pr list --repo [^ ]+|issue list --repo [^ ]+) ?' "$GH/calls.log")" 0 "only api GETs and list calls reach gh"
is "$(grep -cE ' (-X|--method|-f|-F|--field|--input) |^(pr|issue) (close|edit|create|comment|merge|reopen|delete)' "$GH/calls.log")" 0 "no write flag, no closing, editing or commenting"

# ---- (7) the edges of the setup -------------------------------------------------------
banner "(7) a broken brains.toml, no repos, gh missing"
cp "$CC_HOME/brains.toml" "$WORK/brains.toml.good"
printf '[[brain\nname =' > "$CC_HOME/brains.toml"
run --no-cache
check_exit 5 $?
errs "ci-check: brains.toml is broken"
printf '[[brain]]\nname = "app1"\npath = "%s/app1"\nhealth = "ftp://example.invalid/health"\n' "$B" > "$CC_HOME/brains.toml"
run --no-cache
check_exit 5 $?
errs "brain 'app1': health must be an http or https address"
rm -f "$CC_HOME/brains.toml"
rm -rf "$CC_HOME/.git"
run --no-cache
check_exit 0 $?
says "dependabot: not checked — no brain is a git repo with a GitHub remote"
says "flaky: not checked — no brain is a git repo with a GitHub remote"
says "e2e-skipped: not checked — no brain in brains.toml has a health URL"
says "ci-check: 0 problem, 1 ok, 3 not checked"
is "$(jq -c '.errors' "$CC_STATE/summary/ci-check.json")" '["dependabot: no brain is a git repo with a GitHub remote","flaky: no brain is a git repo with a GitHub remote","e2e-skipped: no brain in brains.toml has a health URL"]' "the summary lists what was not checked"
mkdir "$WORK/nogh"
for t in uv git env; do p="$(command -v "$t")"; [ -z "$p" ] || ln -s "$p" "$WORK/nogh/$t"; done
PATH="$WORK/nogh" run --no-cache
check_exit 3 $?
errs "ci-check: missing dependency: gh"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
