#!/usr/bin/env bash
# packs/google/tests/analytics.sh — drive the google pack's analytics offline (ANALYTICS_OFFLINE=1): no Google call is made.
#
# Usage: ./packs/google/tests/analytics.sh
#
# Cases: (1) init writes a starter analytics.yaml and refuses to overwrite it · (2) setup and sync plan
# the right GA and GTM objects, write nothing, and never publish · (3) the spec is validated: event
# names, funnel steps, custom dimensions (parameter and GA-safe name), report metrics, missing project/domain · (4) snippet prints the
# GTM tags and one dataLayer.push per event · (5) the GTM workspace in use is the stored one while it exists, else a listed or fresh one ·
# (6) a missing analytics.yaml is a clear error
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
set -uo pipefail

cd -P "$(dirname "$0")/../../.." || exit 1
SCRIPT="$PWD/packs/google/bin/analytics"
[ -x "$SCRIPT" ] || { echo "packs/google/bin/analytics is not executable" >&2; exit 1; }
command -v uv > /dev/null || { echo "uv is required" >&2; exit 1; }

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-analytics-test.XXXXXX")" && pwd -P)"
. tests/home.sh
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT
export ANALYTICS_OFFLINE=1
# Account defaults come from the throwaway CC_HOME, so the test needs no real analytics.defaults.yaml.
cp packs/google/templates/analytics.defaults.example.yaml "$CC_HOME/analytics.defaults.yaml"

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
check_exit() { if [ "$1" = "$2" ]; then ok "exit $2"; else bad "exit: want $1, got $2"; fi; }
contains() { if grep -qF -- "$2" "$1"; then ok "says: $2"; else bad "$(basename "$1") has no '$2'"; fi; }
lacks() { if grep -qF -- "$2" "$1"; then bad "$(basename "$1") has '$2'"; else ok "no: $2"; fi; }

n=0
case_new() { n=$((n + 1)); printf '\n(%s) %s\n' "$n" "$1"; D="$WORK/case$n"; OUT="$WORK/out$n.txt"; mkdir -p "$D"; }
run() { "$SCRIPT" "$@" > "$OUT" 2>&1; }

case_new "init writes a starter and refuses to overwrite"
run init "$D" --project "Test Site" --domain test.example.com
check_exit 0 $?
contains "$D/analytics.yaml" "project: Test Site"
contains "$D/analytics.yaml" "domain: test.example.com"
contains "$D/analytics.yaml" "Marketing events only"
run init "$D" --project X --domain y.com
check_exit 2 $?
contains "$OUT" "already exists"
run init "$WORK/other"
check_exit 2 $?

case_new "setup and sync plan, write nothing, never publish"
run init "$D" --project "Test Site" --domain test.example.com
cp "$D/analytics.yaml" "$WORK/before.yaml"
run setup "$D"
check_exit 0 $?
contains "$OUT" "would create GA property 'Test Site'"
contains "$OUT" "would create web stream https://test.example.com"
contains "$OUT" "would create GTM web container 'Test Site'"
run sync "$D"
check_exit 0 $?
contains "$OUT" "would GA custom dimension 'method'"
contains "$OUT" "would GA key event 'sign_up'"
contains "$OUT" "would GTM data-layer variable 'method'"
contains "$OUT" "would GTM trigger on dataLayer event 'generate_lead'"
contains "$OUT" "would GTM GA4 event tag for 'sign_up' with method"
contains "$OUT" "would create a GTM container version (not published)"
lacks "$OUT" "publish "
if cmp -s "$WORK/before.yaml" "$D/analytics.yaml"; then ok "analytics.yaml unchanged"; else bad "analytics.yaml changed"; fi
printf 'google_tag:\n  page_location: clean_url\n' >> "$D/analytics.yaml"
run sync "$D"
check_exit 0 $?
contains "$OUT" "would GTM data-layer variable 'clean_url'"
contains "$OUT" "would GTM Google tag fields: page_location = {{dlv - clean_url}}"
printf 'google_tag:\n  Page-Location: x\n' > "$WORK/gt.yaml"; sed '/^google_tag:/,$d' "$D/analytics.yaml" > "$WORK/base.yaml"
cat "$WORK/base.yaml" "$WORK/gt.yaml" > "$D/analytics.yaml"
run sync "$D"
check_exit 2 $?
contains "$OUT" "google_tag 'Page-Location'"

case_new "the spec is validated"
cat > "$D/analytics.yaml" <<'EOF'
project: Bad
domain: bad.example.com
events:
  - name: Sign-Up
  - name: purchase
    params: [value]
  - name: purchase
custom_dimensions:
  - parameter: plan
  - {parameter: value, name: Order-value}
funnels:
  one: {steps: [page_view]}
  ghost: {steps: [page_view, checkout]}
reports:
  empty: {dimensions: [country]}
EOF
run setup "$D"
check_exit 2 $?
contains "$OUT" "event name 'Sign-Up'"
contains "$OUT" "event names repeat"
contains "$OUT" "custom dimension 'plan' is not a parameter of any event"
contains "$OUT" "custom dimension name 'Order-value'"
contains "$OUT" "funnel one: needs at least two steps"
contains "$OUT" "funnel ghost: step 'checkout' is not an event in this file"
contains "$OUT" "report empty: needs metrics"
printf 'domain: x.com\n' > "$D/analytics.yaml"
run sync "$D"
check_exit 2 $?
contains "$OUT" "\`project\` is required"

case_new "snippet: GTM tags and one push per event"
run init "$D" --project "Snip" --domain snip.example.com
run snippet "$D"
check_exit 0 $?
contains "$OUT" "googletagmanager.com/gtm.js"
contains "$OUT" "GoogleTagManager gtmId="
contains "$OUT" "window.dataLayer.push({ event: 'sign_up', method: … })"
contains "$OUT" "window.dataLayer.push({ event: 'generate_lead' })"

case_new "workspace choice: a stale or consumed workspace is replaced (stand-in GTM, no network)"
uv run --quiet --with ruamel.yaml python3 -I "$PWD/packs/google/tests/analytics_workspace.py" "$PWD" > "$OUT" 2>&1
check_exit 0 $?
contains "$OUT" "a fresh workspace is created"
sed 's/^/  /' "$OUT"

case_new "no analytics.yaml"
run setup "$D"
check_exit 5 $?
contains "$OUT" "analytics init"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
