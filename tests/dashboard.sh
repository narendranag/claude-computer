#!/usr/bin/env bash
# tests/dashboard.sh — drive bin/dashboard against temporary projects.
#
# Usage: ./tests/dashboard.sh
#
# The dashboard has one fixed design and calls no model. A fake `claude` is first on the PATH of
# every case and logs each call: no case may make one. XDG_CONFIG_HOME is per case, so an old
# style file can be planted and the user's own is never touched.
#
# Cases: (1) no dashboard yet → exit 5, nothing written · (2) init renders a self-contained page:
# facts escaped, the stylesheet inlined, CSP with the clock's hash, 10 s reload, no model called ·
# (3) a row keeps its timestamp when its contents don't change · (4) `style` and `redesign` are gone ·
# (5) a layout.json from an older version is set aside once, never read, and the style file is left
# alone · (6) writes stay in .dashboard/ and .activity/events.jsonl · (7) a snapshot is labelled and does not reload ·
# (8) init refuses to overwrite; --replace archives, carrying unanswered questions over ·
# (9) links are http(s) or files only · (10) a fact that looks like a placeholder is not expanded ·
# (11) task, question, deliverable and blocker each append one event to .activity/events.jsonl, only on a real
# change: a step (done ok, blocked fail, other statuses in the text), a question (an answer says so), a milestone
# with its link (a URL, or a path inside the project; none for a path outside), a note (a blocker fail, clearing it
# ok); the page and state.json are as before · (12) a log that cannot be written only warns
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
SCRIPT="$ROOT/bin/dashboard"
[ -x "$SCRIPT" ] || { echo "bin/dashboard is not executable" >&2; exit 1; }
command -v uv > /dev/null || { echo "uv is required (bin/dashboard is a uv script)" >&2; exit 1; }

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-dashboard-test.XXXXXX")" && pwd -P)"
. tests/home.sh
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
check_exit() { if [ "$1" = "$2" ]; then ok "exit $2"; else bad "exit: want $1, got $2"; fi; }
contains() { if grep -qF -- "$2" "$1"; then ok "says: $2"; else bad "$(basename "$1") has no '$2'"; fi; }
lacks() { if grep -qF -- "$2" "$1"; then bad "$(basename "$1") has '$2'"; else ok "no: $2"; fi; }
exists() { if [ -e "$1" ]; then ok "exists: ${1#"$CASE"/}"; else bad "missing: ${1#"$CASE"/}"; fi; }
absent() { if [ -e "$1" ]; then bad "should not exist: ${1#"$CASE"/}"; else ok "absent: ${1#"$CASE"/}"; fi; }
same() { if cmp -s "$1" "$2"; then ok "unchanged: $3"; else bad "changed: $3"; fi; }


n=0
case_new() {
  n=$((n + 1))
  printf '\n(%s) %s\n' "$n" "$1"
  CASE="$WORK/case$n"
  PROJ="$CASE/project"
  OUT="$CASE/out.txt"
  LOG="$CASE/claude.log"
  mkdir -p "$PROJ" "$CASE/xdg" "$CASE/bin"
  : > "$LOG"
  cat > "$CASE/bin/claude" <<EOF
#!/bin/sh
echo "call \$*" >> "$LOG"
exit 1
EOF
  chmod +x "$CASE/bin/claude"
  export XDG_CONFIG_HOME="$CASE/xdg" PATH="$CASE/bin:$ORIG_PATH"
}
dash() { (cd "$PROJ" && "$SCRIPT" --dir "$PROJ" "$@") > "$OUT" 2>&1; }
calls() { wc -l < "$LOG" | tr -d ' '; }
no_model() { if [ "$(calls)" = 0 ]; then ok "no model called"; else bad "claude called: $(cat "$LOG")"; fi; }
since() { jq -r --arg id "$2" ".${1}[] | select(.id == \$id) | .since" "$PROJ/.dashboard/state.json"; }
# The page's stylesheet, whatever tool is at hand to hash it.
css_sum() { sed -n '/<style>/,/<\/style>/p' "$1" | cksum; }
ORIG_PATH="$PATH"

case_new "no dashboard yet → exit 5, nothing written"
dash task a pending "A task"
check_exit 5 $?
contains "$OUT" "dashboard init"
dash render
check_exit 5 $?
absent "$PROJ/.dashboard"

case_new "init: a self-contained page with escaped facts, one fixed design, no model"
dash init 'Ship <b>v2</b> & "more"' --goal "Goal <i>text</i>" --task a="First <script>x</script>" --task b="Second"
check_exit 0 $?
P="$PROJ/.dashboard/index.html"
exists "$P"
contains "$P" '<meta http-equiv="refresh" content="10" />'
contains "$P" "script-src 'sha256-"
contains "$P" "Ship &lt;b&gt;v2&lt;/b&gt; &amp; &quot;more&quot;"
contains "$P" "First &lt;script&gt;x&lt;/script&gt;"
lacks "$P" "<script>x</script>"
lacks "$P" "{{"
contains "$P" 'class="dash-clock"'
contains "$P" 'class="dash-updated"'
contains "$P" 'data-status="pending"'
contains "$P" 'Nothing waiting for you'
contains "$P" "--bg: #f4f4f5;"
contains "$P" "prefers-color-scheme: dark"
lacks "$P" "data-slot"
no_model
if [ "$(grep -c '<script>' "$P")" = 1 ]; then ok "exactly one script (the clock)"; else bad "script count: $(grep -c '<script>' "$P")"; fi
# The CSP hash must be the hash of that one script, or the browser blocks the clock.
want="$(python3 - "$P" <<'PY'
import base64, hashlib, re, sys
s = open(sys.argv[1]).read()
print(base64.b64encode(hashlib.sha256(re.findall(r"<script>(.*?)</script>", s, re.S)[0].encode()).digest()).decode())
PY
)"
contains "$P" "sha256-$want"
# A different task gets the same stylesheet around its facts.
css1="$(css_sum "$P")"
dash init "Other" --replace
check_exit 0 $?
if [ -n "$css1" ] && [ "$css1" = "$(css_sum "$P")" ]; then ok "same stylesheet for every task"; else bad "stylesheet differs between tasks"; fi

case_new "a row keeps its timestamp when nothing changes"
dash init "Timestamps" --task a="Alpha" --task b="Beta"
a0="$(since tasks a)"; u0="$(jq -r .updated "$PROJ/.dashboard/state.json")"
cp "$PROJ/.dashboard/index.html" "$CASE/before.html"
sleep 1
dash task a pending
contains "$OUT" "no change"
if [ "$(since tasks a)" = "$a0" ]; then ok "row time kept"; else bad "row time moved on no change"; fi
if [ "$(jq -r .updated "$PROJ/.dashboard/state.json")" = "$u0" ]; then ok "last update kept"; else bad "last update moved on no change"; fi
same "$CASE/before.html" "$PROJ/.dashboard/index.html" "page on no change"
dash task b in_progress --note "half way"
check_exit 0 $?
if [ "$(since tasks b)" != "$a0" ]; then ok "changed row gets a new time"; else bad "changed row kept its old time"; fi
if [ "$(since tasks a)" = "$a0" ]; then ok "other rows keep theirs"; else bad "an unchanged row moved"; fi
dash question q1 "Publish the post?" --default "Wait for you" --hold
contains "$PROJ/.dashboard/index.html" 'data-default="hold"'
dash question q1 --applied
q1="$(since questions q1)"
dash question q1 --applied
if [ "$(since questions q1)" = "$q1" ]; then ok "question time kept"; else bad "question time moved"; fi
dash blocker b1 "Token expired"
dash deliverable d1 "Report" https://example.com/report
contains "$PROJ/.dashboard/index.html" "Token expired"
dash blocker b1 --clear
lacks "$PROJ/.dashboard/index.html" "Token expired"
dash question q1 --answer "yes"
lacks "$PROJ/.dashboard/index.html" "Publish the post?"
no_model

case_new "style and redesign are gone"
dash init "Fixed"
dash style --theme dark --accent '#2a6df4'
check_exit 2 $?
dash redesign
check_exit 2 $?
absent "$CASE/xdg/claude-dashboard"
no_model

case_new "a layout.json from an older version is set aside once and never read"
mkdir -p "$PROJ/.dashboard" "$CASE/xdg/claude-dashboard"
echo '{"css": "body { background: red; }", "layout": "<main data-slot=\"title\"></main>"}' > "$PROJ/.dashboard/layout.json"
echo '{"theme": "dark", "accent": "#2a6df4"}' > "$CASE/xdg/claude-dashboard/style.json"
cp "$CASE/xdg/claude-dashboard/style.json" "$CASE/style.before"
dash init "Legacy"
check_exit 0 $?
contains "$OUT" "was designed by an older version and is ignored"
absent "$PROJ/.dashboard/layout.json"
exists "$PROJ/.dashboard/layout.json.old"
lacks "$PROJ/.dashboard/index.html" "background: red"
contains "$PROJ/.dashboard/index.html" "--bg: #f4f4f5;"
same "$CASE/style.before" "$CASE/xdg/claude-dashboard/style.json" "the old style file"
dash task a pending "Again"
lacks "$OUT" "older version"
dash render
lacks "$OUT" "older version"
if grep -q 'background: red' "$PROJ/.dashboard/layout.json.old"; then ok "the old layout is kept, not deleted"; else bad "the old layout was changed"; fi
no_model

case_new "writes stay in .dashboard/ and the activity log"
echo "keep" > "$PROJ/README.md"
dash init "Confined" --task a="A"
dash task a "done"
dash deliverable d "Readme" README.md
dash snapshot
found="$(cd "$CASE" && find project xdg -type f | sort | tr '\n' ' ')"
case "$found" in
  "project/.activity/events.jsonl project/.dashboard/index.html project/.dashboard/snapshot-"*".html project/.dashboard/state.json project/README.md ")
    ok "only .dashboard/ and .activity/events.jsonl" ;;
  *) bad "files: $found" ;;
esac
contains "$PROJ/.dashboard/index.html" "href=\"file://$PROJ/README.md\""

case_new "a snapshot is labelled and does not reload"
dash init "Snap"
dash snapshot
S="$(cat "$OUT")"
contains "$S" "this copy does not update"
contains "$S" "<title>Snapshot — Snap</title>"
lacks "$S" 'http-equiv="refresh"'

case_new "init refuses to overwrite; --replace archives"
dash init "First task"
dash init "Second task"
check_exit 2 $?
contains "$OUT" "already here"
dash init "Second task" --replace
check_exit 0 $?
if ls "$PROJ/.dashboard/archive/"*/state.json > /dev/null 2>&1; then ok "old state archived"; else bad "no archived state"; fi
contains "$PROJ/.dashboard/index.html" "Second task"

case_new "--replace carries unanswered questions over, not answered ones"
dash init "First task"
dash question qopen "Still open?" --default "Yes"
dash question qdone "Handled?" --default "Yes"
dash question qdone --answer "yes"
dash init "Second task" --replace
check_exit 0 $?
contains "$OUT" "carried 1 open question"
ids="$(jq -r '[.questions[].id] | join(",")' "$PROJ/.dashboard/state.json")"
if [ "$ids" = "qopen" ]; then ok "open question on the new page, answered one archived"; else bad "carried: $ids"; fi

case_new "links: http(s) or files only"
dash init "Links"
dash deliverable d1 "Bad" "javascript:alert(1)"
check_exit 2 $?
dash deliverable d2 "Data" "data:text/html,hi"
check_exit 2 $?
dash deliverable d3 "Good" "https://example.com/x?a=1&b=2"
check_exit 0 $?
contains "$PROJ/.dashboard/index.html" 'href="https://example.com/x?a=1&amp;b=2"'
dash task bad-status "done!" "x"
check_exit 2 $?
dash task "../x" "done" "x"
check_exit 2 $?

case_new "a fact that looks like a placeholder is shown as text, not expanded"
dash init 'Weird {{CSS}} {{TASKS}}' --task a='{{SCRIPT_HASH}}'
check_exit 0 $?
contains "$PROJ/.dashboard/index.html" 'Weird {{CSS}} {{TASKS}}'
contains "$PROJ/.dashboard/index.html" '{{SCRIPT_HASH}}'

case_new "activity: task, question, deliverable and blocker log one event each"
dash init "Act" --task a="First" --task b="Second"
check_exit 0 $?
absent "$PROJ/.activity"
EV="$PROJ/.activity/events.jsonl"
last() { tail -n 1 "$EV" | jq -c "del(.ts)"; }
lines() { wc -l < "$EV" | tr -d ' '; }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
dash task a in_progress
is "$(last)" '{"actor":"main","kind":"step","text":"First (in progress)"}' "task in_progress: a step with the status in its text"
dash task a "done" --note "all green"
is "$(last)" '{"actor":"main","kind":"step","text":"First: all green","status":"ok"}' "task done: status ok, the note after the title"
dash task b blocked --note "no key"
is "$(last)" '{"actor":"main","kind":"step","text":"Second: no key","status":"fail"}' "task blocked: status fail"
dash task c pending "Third"
is "$(last)" '{"actor":"main","kind":"step","text":"Third (pending)"}' "a new task logs its title"
dash question q1 "Which <host>?" --default d1
is "$(last)" '{"actor":"main","kind":"question","text":"Which <host>?"}' "a question: its text, unescaped (the page escapes)"
dash question q1 --answer yes
is "$(last)" '{"actor":"main","kind":"question","text":"Answered: Which <host>? → yes"}' "an answer says so"
echo keep > "$PROJ/README.md"
mkdir -p "$PROJ/docs" && echo x > "$PROJ/docs/plan.md"
dash deliverable d1 "Readme" README.md
is "$(last)" '{"actor":"main","kind":"milestone","text":"Readme","link":"README.md"}' "a deliverable: a milestone with its path"
dash deliverable d2 "Plan" "$PROJ/docs/plan.md"
is "$(last)" '{"actor":"main","kind":"milestone","text":"Plan","link":"docs/plan.md"}' "an absolute path inside the project is logged relative to it"
dash deliverable d3 "Live" "https://example.com/x"
is "$(last)" '{"actor":"main","kind":"milestone","text":"Live","link":"https://example.com/x"}' "a URL is kept"
echo y > "$CASE/outside.md"
dash deliverable d4 "Outside" "$CASE/outside.md"
is "$(last)" '{"actor":"main","kind":"milestone","text":"Outside"}' "a path outside the project is not logged as a link"
dash blocker b1 "Waiting for a key"
is "$(last)" '{"actor":"main","kind":"note","text":"Waiting for a key","status":"fail"}' "a blocker: a note with status fail"
dash blocker b1 --clear
is "$(last)" '{"actor":"main","kind":"note","text":"Blocker cleared: Waiting for a key","status":"ok"}' "clearing a blocker: a note with status ok"
n_before="$(lines)"
dash task a "done" --note "all green"
contains "$OUT" "no change"
dash blocker b9 --clear
dash question q1 --answer yes
is "$(lines)" "$n_before" "a call that changes nothing logs nothing"
is "$n_before" 12 "twelve changes, twelve events"
is "$(jq -r '[.ts | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}[+-][0-9]{2}:[0-9]{2}$")] | all' "$EV" | sort -u)" true "every line has a local ISO timestamp"
is "$("$ROOT/bin/activity" events --json --root "$PROJ" | jq 'length')" 12 "activity events reads the lines back"
is "$(jq -r '[.tasks[].id] | join(",")' "$PROJ/.dashboard/state.json")" "a,b,c" "state.json is as before"
contains "$PROJ/.dashboard/index.html" "Third"

case_new "activity: a log that cannot be written only warns"
dash init "Locked"
mkdir -p "$PROJ/.activity/events.jsonl"
dash task a in_progress "Still saved"
check_exit 0 $?
contains "$OUT" "warning: the activity log was not written"
is "$(jq -r '.tasks[0].title' "$PROJ/.dashboard/state.json")" "Still saved" "the task was saved"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
