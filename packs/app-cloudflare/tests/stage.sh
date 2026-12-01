#!/usr/bin/env bash
# packs/app-cloudflare/tests/stage.sh — packs/app-cloudflare/bin/stage: the stage rules in order, apply's topic changes,
# sweep. Offline: throwaway git repos, a gh stub, a notify stub and a Cloudflare stub (STAGE_GH, STAGE_NOTIFY,
# STAGE_CF), and a brains.toml in a throwaway CC_HOME. Nothing real is touched.
#
# Usage: ./packs/app-cloudflare/tests/stage.sh
#
# Cases: (1) --help, usage errors · (2) rule 1 production topic · (3) rule 2 pin · (4) rule 3 n/a · (5) rule 4
# prototype (backups, app folders, the Worker list) · (6) rule 5 hobby from the kind of the nearest brain · (7) rule 6
# declared open sign-up pilot, allow-list internal, no address printed · (8) rule 7 internal, rule order · (9) apply:
# plan only, set, promote only, a pin that demotes, internal<->hobby switch, never stage-production, public repo
# report-only, another owner, a failing edit · (10) --json shape · (11) gh failures: a repo, the login, no gh · (12)
# sweep: dry run, --yes, notify lines, dedupe, the instance, a broken brains.toml · (13) the Cloudflare Worker list: a
# stub, no secrets, a bad answer, and the API call itself with the network edge replaced
#
# Exit codes: 0 every case passed · 1 a case failed · 3 uv, python3 or git missing
# SC2015: `ok` and `bad` never fail.
# shellcheck disable=SC2015
set -uo pipefail

cd -P "$(dirname "$0")/../../.." || exit 1
ROOT="$PWD"
TOOL="$ROOT/packs/app-cloudflare/bin/stage"
for t in uv python3 git; do
  command -v "$t" > /dev/null 2>&1 || { echo "stage.sh: needs $t" >&2; exit 3; }
done
[ -x "$TOOL" ] || { echo "stage.sh: $TOOL is missing or not executable" >&2; exit 1; }

. tests/home.sh
T="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-stage-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$T" "$CC_HOME"' EXIT
CC_HOME="$(cd "$CC_HOME" && pwd -P)"
export CC_HOME
export CC_STATE="$T/state" CC_SECRETS_FILE="$T/no-secrets.yaml" CC_NOTIFY_BANNER=off HOME="$T/home"
unset XDG_STATE_HOME CC_NOTIFY_FROM
R="$T/repos"
M="$T/meta"
mkdir -p "$R" "$M" "$CC_STATE" "$HOME"

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
has()  { case "$1" in *"$2"*) ok "$3" ;; *) bad "$3 (no '$2' in: $1)" ;; esac; }
lacks() { case "$1" in *"$2"*) bad "$3 (found '$2' in: $1)" ;; *) ok "$3" ;; esac; }
eq()   { [ "$1" = "$2" ] && ok "$3" || bad "$3 (got '$1', want '$2')"; }

# gh stub: `api user` prints $M/login (fails when there is none); `repo view owner/name` prints
# $M/owner__name.json or fails; `repo edit` is logged, and fails while $M/edit-fail exists.
cat > "$T/gh" <<'STUB'
#!/usr/bin/env bash
if [ "$1 $2" = "api user" ]; then
  [ -f "$STAGE_META/login" ] && { cat "$STAGE_META/login"; exit 0; }
  echo "gh: not logged in" >&2; exit 1
fi
if [ "$1 $2" = "repo view" ]; then
  f="$STAGE_META/${3//\//__}.json"
  [ -f "$f" ] && { cat "$f"; exit 0; }
  echo "gh: no such repo $3" >&2; exit 1
fi
if [ "$1 $2" = "repo edit" ]; then
  [ -f "$STAGE_META/edit-fail" ] && { echo "gh: HTTP 403" >&2; exit 1; }
  echo "$*" >> "$STAGE_META/gh-edit.log"; exit 0
fi
exit 2
STUB
# notify stub: one line per call, each argument in brackets
cat > "$T/notify" <<'STUB'
#!/usr/bin/env bash
{ for a in "$@"; do printf '[%s]' "$a"; done; echo; } >> "$STAGE_META/notify.log"
STUB
# cf stub: the account's Worker names, from $STAGE_META/workers.json (an empty list by default; "fail" makes it fail)
cat > "$T/cf" <<'STUB'
#!/usr/bin/env bash
f="$STAGE_META/workers.json"
[ "$(cat "$f" 2> /dev/null)" = fail ] && exit 1
cat "$f" 2> /dev/null || echo '[]'
STUB
chmod +x "$T/gh" "$T/notify" "$T/cf"
export STAGE_GH="$T/gh" STAGE_NOTIFY="$T/notify" STAGE_CF="$T/cf" STAGE_META="$M"
echo example-owner > "$M/login"
: > "$CC_HOME/brains.toml"

# mk <dir>: a git repo with a GitHub origin of the owner (the repo is named for the last part of <dir>).
# meta <dir> <visibility> [topic…]: what gh reports for it. brain <name> <dir> <kind>: a line of brains.toml.
mk() { mkdir -p "$R/$1" && git -C "$R/$1" init -q && git -C "$R/$1" remote add origin "git@github.com:example-owner/${1##*/}.git"; }
meta() {
  local n="${1##*/}" v="$2" topics="" t
  shift 2
  for t in "$@"; do topics="$topics{\"name\":\"$t\"},"; done
  printf '{"nameWithOwner":"example-owner/%s","visibility":"%s","repositoryTopics":[%s]}\n' "$n" "$v" "${topics%,}" > "$M/example-owner__$n.json"
}
wr() { mkdir -p "$(dirname "$R/$1/$2")" && printf '%s\n' "$3" > "$R/$1/$2"; }
brain() { printf '[[brain]]\nname = "%s"\npath = "%s"\nkind = "%s"\n\n' "$1" "$R/$2" "$3" >> "$CC_HOME/brains.toml"; }
deployed() { wr "$1" "${2:-.}/backups/20261130-101010.sql" "-- dump"; }
st() { "$TOOL" check "$R/$1" --json 2> /dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["stage"])'; }
jget() { python3 -c 'import json,sys; d=json.load(sys.stdin); print(eval(sys.argv[1]))' "$1"; }
edits() { cat "$M/gh-edit.log" 2> /dev/null; }
notes() { cat "$M/notify.log" 2> /dev/null; }
reset() { rm -f "$M/gh-edit.log" "$M/notify.log"; }
WR='{ "name": "x" }'

# --- (1) help and usage
out="$("$TOOL" --help 2>&1)"; rc=$?
eq "$rc" 0 "--help exits 0"
has "$out" "stage — " "--help starts with the one-line purpose"
has "$out" "Usage:" "--help has Usage"
has "$out" "Exit codes:" "--help has Exit codes"
has "$out" "STAGE_GH" "--help names STAGE_GH"
has "$out" "STAGE_NOTIFY" "--help names STAGE_NOTIFY"
has "$out" "STAGE_CF" "--help names STAGE_CF"
"$TOOL" > /dev/null 2>&1; rc=$?; eq "$rc" 2 "no subcommand exits 2"
"$TOOL" check --no-such-flag > /dev/null 2>&1; rc=$?; eq "$rc" 2 "unknown flag exits 2"
"$TOOL" check "$T" > /dev/null 2>&1; rc=$?; eq "$rc" 2 "a folder outside git exits 2"

# --- (2) rule 1: the stage-production topic wins over everything
mk r1; meta r1 PRIVATE stage-production; wr r1 .github/ci/config "STAGE=prototype"
eq "$(st r1)" production "rule 1: topic stage-production beats a pin and a missing app"
reset; out="$("$TOOL" apply "$R/r1" --yes 2>&1)"; rc=$?
eq "$rc" 0 "apply on production exits 0"
eq "$(edits)" "" "apply never edits a repo that has stage-production"
has "$out" "yours" "production is reported as yours to set"

# --- (3) rule 2: STAGE= pin
mk r2; meta r2 PRIVATE; wr r2 .github/ci/config "# tuning
CI_JOBS=2
STAGE='pilot'  # pinned"
eq "$(st r2)" pilot "rule 2: STAGE pin in .github/ci/config, quotes and comment stripped, no app needed"
mk r2b; meta r2b PRIVATE; wr r2b .github/ci/config "STAGE=production"
eq "$(st r2b)" production "rule 2: a production pin is reported"
reset; "$TOOL" apply "$R/r2b" --yes > /dev/null 2>&1
eq "$(edits)" "" "a production pin is never written as a topic"
mk r2c; meta r2c PRIVATE; wr r2c .github/ci/config "STAGE=bogus"; wr r2c wrangler.jsonc "$WR"
eq "$(st r2c)" prototype "rule 2: an unknown pin is ignored (falls to the next rules)"
has "$("$TOOL" check "$R/r2c" 2>&1)" "STAGE=bogus is not a stage name; ignored" "rule 2: an unknown pin says so"

# --- (4) rule 3: no Worker app
mk r3; meta r3 PRIVATE; wr r3 package.json '{}'; wr r3 node_modules/x/wrangler.jsonc "$WR"
eq "$(st r3)" "n/a" "rule 3: no wrangler config (node_modules ignored) is n/a"
reset; "$TOOL" apply "$R/r3" --yes > /dev/null 2>&1
eq "$(edits)" "" "n/a writes no topic"

# --- (5) rule 4: prototype unless deployed
mk r4; meta r4 PRIVATE; wr r4 wrangler.jsonc "$WR"
eq "$(st r4)" prototype "rule 4: a Worker with no backups is prototype"
mk r4b; meta r4b PRIVATE; wr r4b .github/ci/config "CI_APP_DIR=studio"; wr r4b studio/wrangler.toml 'name = "x"'; deployed r4b studio
eq "$(st r4b)" internal "rule 4: the app in CI_APP_DIR, deployed, counts"
mk r4c; meta r4c PRIVATE; wr r4c blog/studio/wrangler.json "$WR"; wr r4c studio/wrangler.jsonc "$WR"; deployed r4c studio
has "$("$TOOL" check "$R/r4c" 2>&1)" "deployed: studio/backups/20261130-101010.sql" "rule 4: the app one level below the root, evidence names the dump"
mk r4d; meta r4d PRIVATE; wr r4d wrangler.jsonc "$WR"; wr r4d other/backups/20261130-101010.sql "x"
eq "$(st r4d)" prototype "rule 4: a backups folder beside no app does not count"
# the Worker list: a Worker of that name counts without backups; a name not in the list does not
mk c1; meta c1 PRIVATE; wr c1 wrangler.jsonc '{ "name": "c1-worker" }'
echo '["c1-worker","other"]' > "$M/workers.json"
eq "$(st c1)" internal "rule 4: a Worker of that name on Cloudflare counts as deployed without backups"
has "$("$TOOL" check "$R/c1" 2>&1)" "deployed: Worker c1-worker on Cloudflare" "rule 4: the evidence names the Worker"
mk c2; meta c2 PRIVATE; wr c2 wrangler.jsonc '{ "name": "not-there" }'
eq "$(st c2)" prototype "rule 4: a Worker name not on Cloudflare and no backups is prototype"
mk c2b; meta c2b PRIVATE; wr c2b wrangler.toml 'name = "other"'
eq "$(st c2b)" internal "rule 4: a wrangler.toml name is matched against the Worker list too"
echo '[]' > "$M/workers.json"

# --- (6) rule 5: hobby from the kind of the nearest brain at or above the repo
mk r5; meta r5 PRIVATE; wr r5 wrangler.jsonc "$WR"; deployed r5; brain r5 r5 personal
eq "$(st r5)" hobby "rule 5: a deployed app in a personal brain is hobby"
has "$("$TOOL" check "$R/r5" 2>&1)" "kind: personal" "rule 5: evidence names the kind"
mk r5b; meta r5b PRIVATE; wr r5b wrangler.jsonc "$WR"; deployed r5b; brain r5b r5b family
eq "$(st r5b)" hobby "rule 5: a family brain is hobby too"
mk r5c; meta r5c PRIVATE; wr r5c wrangler.jsonc "$WR"; wr r5c sub/x "x"; brain r5c r5c personal
eq "$(st r5c)" prototype "rule 5 comes after rule 4: not deployed stays prototype"
mk r5d; meta r5d PRIVATE; wr r5d wrangler.jsonc "$WR"; deployed r5d; brain r5d r5d project
eq "$(st r5d)" internal "rule 5: a project brain is not hobby"
has "$("$TOOL" check "$R/r5d" 2>&1)" "kind: project" "rule 5: evidence names a kind that is not hobby"
mk r5e; meta r5e PRIVATE; wr r5e wrangler.jsonc "$WR"; deployed r5e
has "$("$TOOL" check "$R/r5e" 2>&1)" "kind: none" "rule 5: a repo under no brain says kind: none"
# the nearest brain wins: a family folder with a project brain inside it
mkdir -p "$R/fam"; brain fam fam family; brain fam-work fam/work project
mk fam/h1; meta fam/h1 PRIVATE; wr fam/h1 wrangler.jsonc "$WR"; deployed fam/h1
eq "$(st fam/h1)" hobby "rule 5: a repo inside a family brain's folder is hobby"
mk fam/work/w1; meta fam/work/w1 PRIVATE; wr fam/work/w1 wrangler.jsonc "$WR"; deployed fam/work/w1
eq "$(st fam/work/w1)" internal "rule 5: the nearest brain decides (a project inside a family folder)"

# --- (7) rule 6: open sign-up is pilot; an allow-list is not, and no address is printed
BA='{"dependencies":{"better-auth":"1"}}'
mk r6a; meta r6a PRIVATE; wr r6a wrangler.jsonc '{ "vars": { "APP_URL": "https://a.example" } }'; wr r6a package.json "$BA"; deployed r6a
eq "$(st r6a)" internal "rule 6: better-auth and no ALLOWED_EMAILS is internal (sign-in may be gated in code: open is declared)"
has "$("$TOOL" check "$R/r6a" 2>&1)" "sign-in gated in code" "rule 6: says the gate is in code"
mk r6s; meta r6s PRIVATE; wr r6s wrangler.jsonc '{ "vars": { "SIGNUP": "open", "ALLOWED_EMAILS": "a@example.com" } }'; wr r6s package.json "$BA"; deployed r6s
eq "$(st r6s)" pilot "rule 6: SIGNUP \"open\" in the Worker vars is pilot"
has "$("$TOOL" check "$R/r6s" 2>&1)" 'SIGNUP: "open"' "rule 6: evidence names SIGNUP"
mk r6b; meta r6b PRIVATE; wr r6b wrangler.jsonc '{ "vars": { "ALLOWED_EMAILS": "*" } }'; wr r6b package.json "$BA"; deployed r6b
eq "$(st r6b)" pilot "rule 6: ALLOWED_EMAILS \"*\" is pilot"
has "$("$TOOL" check "$R/r6b" 2>&1)" 'ALLOWED_EMAILS: "*"' "rule 6: evidence names the wildcard"
mk r6c; meta r6c PRIVATE; wr r6c wrangler.jsonc '{ "vars": { "ALLOWED_EMAILS": "" } }'; wr r6c package.json "$BA"; deployed r6c
eq "$(st r6c)" internal "rule 6: empty ALLOWED_EMAILS is internal (not a declaration)"
mk r6d; meta r6d PRIVATE
wr r6d wrangler.jsonc '// comment
{
  /* block */
  "name": "x", // trailing
  "vars": { "APP_URL": "https://r6d.example/a//b", "NOTE": "a /* not a comment */ b", "ALLOWED_EMAILS": "secret.one@example.com, secret.two@example.com,secret.three@example.org", },
}'
wr r6d package.json "$BA"; deployed r6d
eq "$(st r6d)" internal "rule 6: a JSONC allow-list (comments, URLs with //, trailing commas) is internal"
out="$("$TOOL" check "$R/r6d" 2>&1)"; outj="$("$TOOL" check "$R/r6d" --json 2>&1)"
has "$out" "ALLOWED_EMAILS: 3 addresses" "rule 6: evidence counts the addresses"
lacks "$out$outj" "secret" "rule 6: no email address is printed (text and json)"
lacks "$out$outj" "@" "rule 6: no @ in the output"
mk r6e; meta r6e PRIVATE; wr r6e wrangler.toml '[vars]
ALLOWED_EMAILS = "a@example.com"'; wr r6e package.json "$BA"; deployed r6e
eq "$(st r6e)" internal "rule 6: a wrangler.toml allow-list is internal"
mk r6f; meta r6f PRIVATE; wr r6f wrangler.jsonc "$WR"; wr r6f package.json '{"devDependencies":{"better-auth":"1"}}'; deployed r6f
eq "$(st r6f)" internal "rule 6: better-auth only in devDependencies is not open sign-up"
mk r6g; meta r6g PRIVATE; wr r6g wrangler.jsonc '{ "vars": { "SIGNUP": "open" } }'; wr r6g package.json '{"dependencies":{"hono":"1"}}'; deployed r6g
eq "$(st r6g)" internal "rule 6: SIGNUP \"open\" without better-auth is not open sign-up"

# --- (8) rule 7 and the rule order
mk r7; meta r7 PRIVATE; wr r7 wrangler.jsonc "$WR"; wr r7 package.json '{"dependencies":{"hono":"1"}}'; deployed r7
eq "$(st r7)" internal "rule 7: deployed with no sign-in is internal"
has "$("$TOOL" check "$R/r7" 2>&1)" "auth: none" "rule 7: evidence says there is no sign-in"
mk ro; meta ro PRIVATE; wr ro wrangler.jsonc '{ "vars": { "SIGNUP": "open" } }'; wr ro package.json "$BA"; deployed ro; brain ro ro personal
eq "$(st ro)" hobby "order: a personal brain (rule 5) beats open sign-up (rule 6)"
mk ro2; meta ro2 PRIVATE; wr ro2 .github/ci/config "STAGE=pilot"; wr ro2 wrangler.jsonc "$WR"; deployed ro2; brain ro2 ro2 personal
eq "$(st ro2)" pilot "order: a pin (rule 2) beats a personal brain (rule 5)"
mk ro3; meta ro3 PRIVATE stage-production; wr ro3 wrangler.jsonc "$WR"; brain ro3 ro3 personal
eq "$(st ro3)" production "order: the production topic (rule 1) beats a personal brain"
mk ro4; meta ro4 PRIVATE; wr ro4 wrangler.jsonc "$WR"; brain ro4 ro4 personal
eq "$(st ro4)" prototype "order: not deployed (rule 4) beats a personal brain"
mk ro5; meta ro5 PRIVATE; wr ro5 .github/ci/config "STAGE=internal"
eq "$(st ro5)" internal "order: a pin (rule 2) beats no Worker app (rule 3)"

# --- (9) apply
# plan only, then set: a repo with no topic gets one
mk a1; meta a1 PRIVATE; wr a1 wrangler.jsonc "$WR"; deployed a1
reset; out="$("$TOOL" apply "$R/a1" 2>&1)"; rc=$?
eq "$rc" 0 "apply without --yes exits 0"
eq "$(edits)" "" "apply without --yes edits nothing"
has "$out" "set stage-internal" "apply without --yes prints the plan"
has "$out" "plan only; --yes applies it" "apply without --yes says how to apply"
reset; "$TOOL" apply "$R/a1" --yes > /dev/null 2>&1; rc=$?
eq "$rc" 0 "apply --yes exits 0"
eq "$(edits)" "repo edit example-owner/a1 --add-topic stage-internal" "apply --yes adds the topic only"
eq "$(notes)" "" "apply (not sweep) sends no notify line"
# replaces the other stage topics, keeps unrelated ones
mk a2; meta a2 PRIVATE stage-prototype python; wr a2 wrangler.jsonc "$WR"; deployed a2
reset; "$TOOL" apply "$R/a2" --yes > /dev/null 2>&1
eq "$(edits)" "repo edit example-owner/a2 --add-topic stage-internal --remove-topic stage-prototype" "apply --yes removes the old stage topic in one edit and leaves others"
# promote only
mk a3; meta a3 PRIVATE stage-pilot; wr a3 wrangler.jsonc "$WR"; deployed a3
reset; out="$("$TOOL" apply "$R/a3" --yes 2>&1)"; rc=$?
eq "$rc" 0 "not demoting exits 0"
eq "$(edits)" "" "promote only: stage-pilot is not lowered to internal"
has "$out" "looks like internal; not demoting" "promote only: says so"
# a pin demotes: the repo's own word
mk a3b; meta a3b PRIVATE stage-pilot; wr a3b .github/ci/config "STAGE=hobby"
reset; "$TOOL" apply "$R/a3b" --yes > /dev/null 2>&1
eq "$(edits)" "repo edit example-owner/a3b --add-topic stage-hobby --remove-topic stage-pilot" "a STAGE= pin demotes (pilot to hobby) and removes the higher topic"
# internal <-> hobby switch (same rank)
mk a4; meta a4 PRIVATE stage-internal; wr a4 wrangler.jsonc "$WR"; deployed a4; brain a4 a4 personal
reset; "$TOOL" apply "$R/a4" --yes > /dev/null 2>&1
eq "$(edits)" "repo edit example-owner/a4 --add-topic stage-hobby --remove-topic stage-internal" "internal to hobby switches"
mk a5; meta a5 PRIVATE stage-hobby; wr a5 wrangler.jsonc "$WR"; deployed a5
reset; "$TOOL" apply "$R/a5" --yes > /dev/null 2>&1
eq "$(edits)" "repo edit example-owner/a5 --add-topic stage-internal --remove-topic stage-hobby" "hobby to internal switches"
# already right
mk a6; meta a6 PRIVATE stage-internal; wr a6 wrangler.jsonc "$WR"; deployed a6
reset; out="$("$TOOL" apply "$R/a6" --yes 2>&1)"
eq "$(edits)" "" "an already-correct topic is left alone"
has "$out" "already stage-internal" "an already-correct topic says so"
# production topic stays, even if the rules say prototype
mk a7; meta a7 PRIVATE stage-production stage-pilot; wr a7 wrangler.jsonc "$WR"
reset; "$TOOL" apply "$R/a7" --yes > /dev/null 2>&1
eq "$(edits)" "" "stage-production is never removed"
# a computed production (a pin) is never written either, on a repo with another topic
mk a7b; meta a7b PRIVATE stage-pilot; wr a7b .github/ci/config "STAGE=production"
reset; out="$("$TOOL" apply "$R/a7b" --yes 2>&1)"
eq "$(edits)" "" "a production pin writes nothing even over another topic"
has "$out" "you set stage-production by hand" "a production pin says it is yours to set"
# public repo: report only
mk a8; meta a8 PUBLIC; wr a8 wrangler.jsonc "$WR"; deployed a8
reset; out="$("$TOOL" apply "$R/a8" --yes 2>&1)"; rc=$?
eq "$rc" 0 "a public repo exits 0"
eq "$(edits)" "" "a public repo is never written"
has "$out" "public repo: report only" "a public repo says you set it"
eq "$("$TOOL" check "$R/a8" --json | jget 'd["action"]["kind"], d["action"]["add"]')" "('report', 'stage-internal')" "a public repo's action is a report naming the topic"
# another owner's repo
mkdir -p "$R/a9" && git -C "$R/a9" init -q && git -C "$R/a9" remote add origin "https://github.com/someone/a9.git"; wr a9 wrangler.jsonc "$WR"
reset; out="$("$TOOL" apply "$R/a9" --yes 2>&1)"; rc=$?
eq "$rc" 0 "another owner's repo exits 0"
eq "$(edits)" "" "another owner's repo is never written"
has "$out" "not example-owner" "another owner's repo is skipped, with the reason"
# a gh edit that fails: exit 1, and no notify line
mk a10; meta a10 PRIVATE; wr a10 wrangler.jsonc "$WR"; deployed a10
touch "$M/edit-fail"; reset; out="$("$TOOL" apply "$R/a10" --yes 2>&1)"; rc=$?
eq "$rc" 1 "a failing gh repo edit exits 1"
has "$out" "gh repo edit failed" "a failing gh repo edit says so"
rm -f "$M/edit-fail"
# no argument: the folder you are in
reset; out="$(cd "$R/a6" && "$TOOL" check 2>&1)"
has "$out" "example-owner/a6: internal" "check with no folder reads the current repo"

# --- (10) --json shape
j="$("$TOOL" check "$R/a2" --json 2> /dev/null)"
eq "$(printf '%s' "$j" | jget 'sorted(d.keys())')" "['action', 'current', 'error', 'evidence', 'path', 'rank', 'reason', 'repo', 'stage', 'visibility']" "check --json keys"
eq "$(printf '%s' "$j" | jget 'd["repo"], d["stage"], d["rank"], d["current"], d["action"]["kind"], d["action"]["add"], d["action"]["remove"]')" "('example-owner/a2', 'internal', 1, ['stage-prototype'], 'set', 'stage-internal', ['stage-prototype'])" "check --json values"
eq "$(printf '%s' "$j" | jget 'd["evidence"][-1]')" "deployed, sign-in limited to an allow-list or none" "check --json evidence ends with the deciding line"
eq "$(printf '%s' "$j" | jget 'd["visibility"]')" "PRIVATE" "check --json carries the visibility"
aj="$("$TOOL" apply "$R/a1" --yes --json 2> /dev/null)"
eq "$(printf '%s' "$aj" | jget 'd["applied"], d["action"]["kind"]')" "(True, 'set')" "apply --yes --json says it applied"

# --- (11) gh cannot read a repo or your login, or is missing
mk g1; wr g1 wrangler.jsonc "$WR"
"$TOOL" check "$R/g1" > /dev/null 2>&1; rc=$?
eq "$rc" 75 "gh failing on a repo exits 75"
mv "$M/login" "$M/login.off"
out="$("$TOOL" check "$R/a6" 2>&1)"; rc=$?
eq "$rc" 75 "gh failing to give your login exits 75"
has "$out" "could not read your GitHub login" "gh failing to give your login says so"
reset; "$TOOL" apply "$R/a1" --yes > /dev/null 2>&1
eq "$(edits)" "" "with no login nothing is written"
mv "$M/login.off" "$M/login"
STAGE_GH="$T/no-such-gh" "$TOOL" check "$R/a6" > /dev/null 2>&1; rc=$?
eq "$rc" 3 "no gh exits 3"
# a repo with no GitHub origin needs no login and no gh
mkdir -p "$R/g2" && git -C "$R/g2" init -q; wr g2 wrangler.jsonc "$WR"
out="$(STAGE_GH="$T/no-such-gh" "$TOOL" check "$R/g2" 2>&1)"; rc=$?
eq "$rc" 0 "a repo with no origin is read without gh"
has "$out" "no GitHub origin" "a repo with no origin is skipped, with the reason"

# --- (12) sweep
rm -f "$M"/example-owner__*.json
: > "$CC_HOME/brains.toml"
for n in s1 s2 s3 s4; do mk "$n"; wr "$n" wrangler.jsonc "$WR"; done
deployed s1; meta s1 PRIVATE                       # -> internal, no topic: set
deployed s2; meta s2 PRIVATE stage-internal        # -> internal, already right
deployed s3; meta s3 PRIVATE stage-prototype       # -> internal: promote
meta s4 PRIVATE stage-pilot; deployed s4           # -> internal, not demoting
mkdir -p "$R/s5" && git -C "$R/s5" init -q                  # no origin: skipped
mkdir -p "$R/s1/nested"                                     # same git toplevel as s1: deduped
brain s1 s1 project; brain s1-nested s1/nested project; brain s2 s2 project; brain s3 s3 project; brain s4 s4 project
brain s5 s5 project; brain gone missing project
# the instance is swept too: its folder is a git repo with a GitHub origin
git -C "$CC_HOME" init -q && git -C "$CC_HOME" remote add origin "git@github.com:example-owner/my-instance.git"; meta my-instance PRIVATE
reset
out="$("$TOOL" sweep 2>&1)"; rc=$?
eq "$rc" 0 "sweep dry run exits 0"
eq "$(edits)" "" "sweep without --yes edits nothing"
eq "$(notes)" "" "sweep without --yes sends nothing"
has "$out" "example-owner/s1" "sweep lists s1"
has "$out" "example-owner/my-instance" "sweep lists the instance"
has "$out" "set stage-internal" "sweep shows the set action"
has "$out" "not demoting" "sweep shows the hold"
has "$out" "dry run: nothing changed" "sweep without --yes says it changed nothing"
lacks "$out" "s5" "sweep skips a repo with no GitHub origin"
eq "$(printf '%s\n' "$out" | grep -c '^example-owner/s1 ')" 1 "sweep dedupes by git toplevel"
sj="$("$TOOL" sweep --json 2> /dev/null)"
eq "$(printf '%s' "$sj" | jget 'd["yes"], [(r["repo"], r["action"]["kind"]) for r in d["repos"]]')" "(False, [('example-owner/my-instance', 'none'), ('example-owner/s1', 'set'), ('example-owner/s2', 'none'), ('example-owner/s3', 'set'), ('example-owner/s4', 'hold')])" "sweep --json rows"
reset
out="$("$TOOL" sweep --yes 2>&1)"; rc=$?
eq "$rc" 0 "sweep --yes exits 0"
eq "$(edits | sort)" "repo edit example-owner/s1 --add-topic stage-internal
repo edit example-owner/s3 --add-topic stage-internal --remove-topic stage-prototype" "sweep --yes edits exactly the two repos that change"
eq "$(notes | wc -l | tr -d ' ')" 2 "sweep --yes adds one notify line per changed topic"
has "$(notes)" "[stage: example-owner/s1 none → internal (deployed, sign-in limited to an allow-list or none)][--from][stage][--brain][]" "notify line: repo, old, new, evidence, from stage, no brain"
has "$(notes)" "[stage: example-owner/s3 prototype → internal" "notify line for the promoted repo"
lacks "$(notes)" "--urgent" "the notify lines are not urgent"
has "$out" "set stage-internal (applied)" "sweep --yes marks the applied rows"
# the same run with the real notify: the line lands in the notify log
rm -f "$M/gh-edit.log"; meta s1 PRIVATE; meta s3 PRIVATE stage-prototype
out="$(STAGE_NOTIFY="" "$TOOL" sweep --yes 2>&1)"; rc=$?
eq "$rc" 0 "sweep --yes with the product's notify exits 0"
eq "$(grep -c 'stage: example-owner/s1 none' "$CC_STATE/notify.jsonl" 2> /dev/null)" 1 "the product's notify logs the line"
# a failing notify never fails the sweep
cat > "$T/notify-bad" <<'STUB'
#!/usr/bin/env bash
echo "log is read-only" >&2; exit 1
STUB
chmod +x "$T/notify-bad"; meta s1 PRIVATE; reset
out="$(STAGE_NOTIFY="$T/notify-bad" "$TOOL" sweep --yes 2>&1)"; rc=$?
eq "$rc" 0 "a failing notify does not fail sweep"
has "$out" "could not add the line to the notify log: log is read-only" "a failing notify is reported"
# a repo whose edit fails: exit 1
touch "$M/edit-fail"; meta s1 PRIVATE; reset
"$TOOL" sweep --yes > /dev/null 2>&1; rc=$?
eq "$rc" 1 "sweep --yes exits 1 when an edit fails"
eq "$(notes)" "" "a failed edit sends no notify line"
rm -f "$M/edit-fail"
# a repo gh cannot read: the others are still listed, exit 75
rm -f "$M/example-owner__s2.json"
out="$("$TOOL" sweep 2>&1)"; rc=$?
eq "$rc" 75 "sweep exits 75 when gh cannot read one repo"
has "$out" "example-owner/s1" "sweep still lists the repos it could read"
meta s2 PRIVATE stage-internal
# a broken brains.toml
cp "$CC_HOME/brains.toml" "$T/brains.good"
printf '[[brain]]\nname = "dup"\npath = "%s/s1"\n[[brain]]\nname = "dup"\npath = "%s/s2"\n' "$R" "$R" > "$CC_HOME/brains.toml"
out="$("$TOOL" sweep 2>&1)"; rc=$?
eq "$rc" 5 "a broken brains.toml exits 5"
has "$out" "brains.toml is broken" "a broken brains.toml says so"
cp "$T/brains.good" "$CC_HOME/brains.toml"

# --- (13) the Cloudflare Worker list: failing, no secrets, a bad answer, and the API call itself
echo fail > "$M/workers.json"
mk c3; meta c3 PRIVATE; wr c3 wrangler.jsonc '{ "name": "c3" }'; deployed c3
has "$("$TOOL" check "$R/c3" 2>&1)" "Cloudflare Worker list unavailable" "a failing Worker list falls back to backups and says so"
eq "$(st c3)" internal "a failing Worker list: backups still count"
mk c3b; meta c3b PRIVATE; wr c3b wrangler.jsonc '{ "name": "c1-worker" }'
echo '["c1-worker"]' > "$M/workers.json"
eq "$(st c3b)" internal "a working Worker list: the Worker counts"
echo fail > "$M/workers.json"
eq "$(st c3b)" prototype "a failing Worker list and no backups: prototype, never deployed on a guess"
echo '{"result":["c1-worker"]}' > "$M/workers.json"
has "$("$TOOL" check "$R/c3b" 2>&1)" "Cloudflare Worker list unavailable" "a Worker list that is not a JSON list is unavailable"
echo 'not json' > "$M/workers.json"
eq "$(st c3b)" prototype "a Worker list that is not JSON is unavailable"
# no STAGE_CF and no secrets store: the API is never reached, backups decide
out="$(env -u STAGE_CF "$TOOL" check "$R/c3" 2>&1)"
has "$out" "Cloudflare Worker list unavailable" "with no secrets the list is unavailable and the evidence says so"
has "$out" "deployed: backups/20261130-101010.sql" "with no secrets backups decide"
rm -f "$M/workers.json"

# the API call, with urlopen replaced (the network edge): the names from `id`, and every failure is None
cat > "$T/cf_api.py" <<'PY'
import contextlib, importlib.machinery, importlib.util, io, json, sys, urllib.error

tool = sys.argv[1]
loader = importlib.machinery.SourceFileLoader("stage_tool", tool)
spec = importlib.util.spec_from_loader("stage_tool", loader)
stage = importlib.util.module_from_spec(spec)
loader.exec_module(stage)

TOKEN = "tok-123-secret"
seen = {}


class Resp:
    def __init__(self, body):
        self.body = body

    def __enter__(self):
        return self

    def __exit__(self, *a):
        return False

    def read(self, n=-1):
        return self.body


def answer(body):
    def fake(req, timeout=None):
        seen["url"], seen["auth"], seen["timeout"] = req.full_url, req.get_header("Authorization"), timeout
        if isinstance(body, Exception):
            raise body
        return Resp(body if isinstance(body, bytes) else json.dumps(body).encode())
    return fake


def secrets(name, field):
    return {"api_token": TOKEN, "account_id": "abc123"}[field]


stage.cc.secret = secrets
buf = io.StringIO()
fails = 0


def want(got, expected, label):
    global fails
    if got == expected:
        print("ok", label)
    else:
        fails += 1
        print("FAIL", label, "got", got, "want", expected)


with contextlib.redirect_stdout(buf), contextlib.redirect_stderr(buf):
    stage.urllib.request.urlopen = answer({"success": True, "result": [{"id": "w1"}, {"id": "w2", "x": 1}, {"no": "id"}]})
    names = stage.cloudflare_workers()
    stage.urllib.request.urlopen = answer({"success": False, "result": [{"id": "w1"}]})
    unsuccessful = stage.cloudflare_workers()
    stage.urllib.request.urlopen = answer({"success": True, "result": "nope"})
    not_list = stage.cloudflare_workers()
    stage.urllib.request.urlopen = answer(b"<html>")
    not_json = stage.cloudflare_workers()
    stage.urllib.request.urlopen = answer(urllib.error.URLError("offline"))
    offline = stage.cloudflare_workers()
    stage.urllib.request.urlopen = answer(urllib.error.HTTPError("u", 403, "forbidden", {}, None))
    forbidden = stage.cloudflare_workers()

    def no_secret(name, field):
        raise stage.cc.CCError(5, "secret not set")
    stage.cc.secret = no_secret
    seen.clear()
    stage.urllib.request.urlopen = answer({"success": True, "result": [{"id": "w1"}]})
    unset = stage.cloudflare_workers()
    asked = bool(seen)

want(names, {"w1", "w2"}, "the API call reads each result's id")
want(unsuccessful, None, "success false is None")
want(not_list, None, "a result that is not a list is None")
want(not_json, None, "a body that is not JSON is None")
want(offline, None, "offline is None")
want(forbidden, None, "an HTTP error is None")
want(unset, None, "no secret is None")
want(asked, False, "no secret means no request")
want(TOKEN in buf.getvalue(), False, "the token is never printed")
sys.exit(1 if fails else 0)
PY
out="$(uv run --no-project python "$T/cf_api.py" "$TOOL" 2>&1)"; rc=$?
eq "$rc" 0 "the Cloudflare API call: names, every failure None, no token printed"
case "$out" in *FAIL*) printf '%s\n' "$out" >&2 ;; esac
lacks "$out" "tok-123-secret" "the token is not in the test output"
# the request itself: the URL and the bearer header
cat > "$T/cf_req.py" <<'PY'
import importlib.machinery, importlib.util, json, sys

loader = importlib.machinery.SourceFileLoader("stage_tool", sys.argv[1])
spec = importlib.util.spec_from_loader("stage_tool", loader)
stage = importlib.util.module_from_spec(spec)
loader.exec_module(stage)
stage.cc.secret = lambda name, field: {"api_token": "tok-123-secret", "account_id": "abc123"}[field]
got = {}


class Resp:
    def __enter__(self):
        return self

    def __exit__(self, *a):
        return False

    def read(self, n=-1):
        return b'{"success": true, "result": []}'


def fake(req, timeout=None):
    got["url"], got["auth"] = req.full_url, req.get_header("Authorization")
    return Resp()


stage.urllib.request.urlopen = fake
stage.cloudflare_workers()
print(got["url"])
print(got["auth"] == "Bearer tok-123-secret")
PY
out="$(uv run --no-project python "$T/cf_req.py" "$TOOL" 2>&1)"
eq "$(printf '%s\n' "$out" | sed -n 1p)" "https://api.cloudflare.com/client/v4/accounts/abc123/workers/scripts" "the API call asks for the account's Worker scripts"
eq "$(printf '%s\n' "$out" | sed -n 2p)" "True" "the API call sends the token as a bearer header"

printf '%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
