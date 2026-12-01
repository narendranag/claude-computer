#!/usr/bin/env bash
# tests/console.sh — bin/console: the local server, its pages, its actions and Sessions (docs/CONSOLE.md).
#
# Usage: ./tests/console.sh
#
# Everything runs in a throwaway HOME-less setup: CC_HOME, CC_STATE and the brains' folders are temp dirs,
# the port is a free one picked at random, the clock is CC_CONSOLE_NOW, and the browser opener is a stub
# that logs its arguments, so no case opens a browser or touches a real instance. Every server started
# here is stopped by a trap.
#
# Cases: (1) no server needed: `state` · (2) every page's status and text · (3) the safety rules: Host 421,
# methods 405, no CORS, the headers, the Content-Security-Policy hash · (4) no path traversal · (5) a brain's
# dashboard page served as it is · (6) blocks that are not ok: missing, broken, stale, newer · (7) escaping ·
# (8) the map-check summary the console reads · (8b) the fleet pack's Machines list · (9) `open` with the stub opener, `stop` · (10) a port that is
# not the console's · then, on a second throwaway instance and its own servers, with stand-ins for herdr,
# tmux, ccusage, claude, the editor and launchctl that answer from files: (11) /act refuses anything but the
# console's own page: no or bad token, a foreign Origin, the wrong content type, an oversize body, an action
# not on the list, a brain given as a path · (12) each questions action and its Undo · (13) each tasks action
# and its Undo, to the same bytes, and a stale checksum · (14) open a folder, an editor, a session ·
# (15) the controls on the pages, hidden until the script runs · (16) the Sessions page: grouping, blocked
# first, cost and its cache, tmux, no backend · (17) a tmux window, the brief as one argument · (18) the
# blocked-session watch notifies once · (19) the login job's plist, install and uninstall · (20) Sessions as one
# view: the groups, the stat tiles and their colours, the waiting badge, a brain's Overview, Board, Plan and Live, a
# brain without an activity log, the JSON twins, and /dashboards redirecting to /sessions.
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
# SC2015: `ok` and `bad` never fail, so A && ok || bad is if-then-else here.
# shellcheck disable=SC2015
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
command -v uv > /dev/null || { echo "uv is required (the tools are uv scripts)" >&2; exit 1; }
command -v curl > /dev/null || { echo "curl is required" >&2; exit 1; }
command -v jq > /dev/null || { echo "jq is required" >&2; exit 1; }
command -v python3 > /dev/null || { echo "python3 is required" >&2; exit 1; }

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-console-test.XXXXXX")" && pwd -P)"
. tests/home.sh
CC_STATE="$WORK/state"
CC_CONSOLE_NOW="2026-12-01T12:00:00+00:00"
CC_NOTIFY_BANNER=off
TZ=UTC # "today" is this computer's local date; the fixtures' times are UTC
# the real herdr, tmux, ccusage, claude and launchctl are never run: every case names its own stand-ins
CC_SESSIONS_HERDR="$WORK/none"
CC_SESSIONS_TMUX="$WORK/none"
CC_SESSIONS_CCUSAGE="$WORK/none"
CC_SESSIONS_CLAUDE="$WORK/none"
CC_CONSOLE_LAUNCHCTL="$WORK/none"
export TZ CC_STATE CC_CONSOLE_NOW CC_NOTIFY_BANNER CC_SESSIONS_HERDR CC_SESSIONS_TMUX CC_SESSIONS_CCUSAGE CC_SESSIONS_CLAUDE CC_CONSOLE_LAUNCHCTL
unset XDG_STATE_HOME CC_NOTIFY_FROM CC_CONSOLE_PORT CC_CONSOLE_OPENER CC_CONSOLE_EDITOR CC_CONSOLE_WATCH_EVERY
PATH="$ROOT/bin:$PATH"
OUT="$WORK/out.txt"
HDR="$WORK/headers.txt"
OTHER_PID=""
SERVER_PID=""
SERVER3_PID=""
SERVER4_PID=""
SERVER5_PID=""
cleanup() {
  console stop > /dev/null 2>&1
  [ -n "$SERVER_PID" ] && kill "$SERVER_PID" 2> /dev/null
  [ -n "$OTHER_PID" ] && kill "$OTHER_PID" 2> /dev/null
  [ -n "$SERVER3_PID" ] && kill "$SERVER3_PID" 2> /dev/null
  [ -n "$SERVER4_PID" ] && kill "$SERVER4_PID" 2> /dev/null
  [ -n "$SERVER5_PID" ] && kill "$SERVER5_PID" 2> /dev/null
  rm -rf "$WORK" "$CC_HOME"
}
trap cleanup EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
check_exit() { if [ "$1" = "$2" ]; then ok "exit $2"; else bad "exit: want $1, got $2 ($(head -c 300 "$OUT" 2> /dev/null))"; fi; }
says() { if grep -qF -- "$1" "$OUT"; then ok "says: $1"; else bad "no '$1' in: $(head -c 300 "$OUT")"; fi; }
lacks() { if grep -qF -- "$1" "$OUT"; then bad "has '$1'"; else ok "no: $1"; fi; }
hsays() { if grep -qiF -- "$1" "$HDR"; then ok "header: $1"; else bad "no header '$1' in: $(head -c 400 "$HDR")"; fi; }
hlacks() { if grep -qiF -- "$1" "$HDR"; then bad "header has '$1'"; else ok "no header: $1"; fi; }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
run() { "$@" > "$OUT" 2>&1; }

PORT="$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')"
PORT2="$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')"
BASE="http://127.0.0.1:$PORT"
export CC_CONSOLE_PORT="$PORT"

# get PATH [curl args]: the body in $OUT, the headers in $HDR, the status in $CODE. --path-as-is keeps ../ for the server to see.
get() {
  p="$1"
  shift
  CODE="$(curl -s --path-as-is --max-time 10 -D "$HDR" -o "$OUT" -w '%{http_code}' "$@" "$BASE$p")"
}
code_is() { if [ "$CODE" = "$1" ]; then ok "$2 -> $1"; else bad "$2: want $1, got $CODE ($(head -c 200 "$OUT"))"; fi; }
edit_json() { jq "$2" "$1" > "$1.tmp" && mv "$1.tmp" "$1"; }

# ---------------------------------------------------------------- fixtures
# claude-computer (the instance, CC_HOME, with no TASKS.md), alpha (a dashboard with open questions), beta (none)
mkdir -p "$WORK/alpha" "$WORK/beta" "$CC_HOME/machines" "$CC_STATE"
printf '# alpha\n' > "$WORK/alpha/CLAUDE.md"
printf '## Now\n- [ ] ship it 📅 2026-12-02 #web\n- [ ] second thing\n\n## Next\n- [ ] later thing\n\n## Later\n- [ ] one day #idea\n\n## Done\n- [x] old ✅ 2026-11-01\n' > "$WORK/alpha/TASKS.md"
printf '[[brain]]\nname = "alpha"\npath = "%s"\nnote = "the site"\n\n[[brain]]\nname = "beta"\npath = "%s"\n' "$WORK/alpha" "$WORK/beta" > "$CC_HOME/brains.toml"
dashboard --dir "$WORK/alpha" init "Alpha task" --goal "ship the site" --task one=First --task two=Second > /dev/null 2>&1
dashboard --dir "$WORK/alpha" task one "done" > /dev/null 2>&1
dashboard --dir "$WORK/alpha" question q-hold "Pick the <script>alert(1)</script> release?" --default "ship Friday" --hold > /dev/null 2>&1
dashboard --dir "$WORK/alpha" question q-prop "Rename the repo?" --default "keep the name" > /dev/null 2>&1
dashboard --dir "$WORK/alpha" question q-applied "Use tabs?" --default "yes" --applied > /dev/null 2>&1
dashboard --dir "$WORK/alpha" question q-parked "Move the docs?" --hold > /dev/null 2>&1
dashboard --dir "$WORK/alpha" question q-done "Old question?" --hold > /dev/null 2>&1
AS="$WORK/alpha/.dashboard/state.json"
edit_json "$AS" '.updated = "2026-12-01T10:00:00+00:00"
  | (.questions[] | select(.id == "q-parked")) += {resolution: "parked"}
  | (.questions[] | select(.id == "q-done")) += {answer: "yes", resolution: "answered"}'
# the log `dashboard` wrote carries today's real clock: replace it with one on the console's clock (2026-12-01)
mkdir -p "$WORK/alpha/.activity"
cat > "$WORK/alpha/.activity/events.jsonl" << 'EOF'
{"ts":"2026-12-01T09:00:00+00:00","kind":"step","actor":"main","text":"Schema: 12 tests","phase":"A"}
{"ts":"2026-12-01T09:10:00+00:00","kind":"agent-start","actor":"a1","text":"Build the schema","model":"sonnet","role":"implementer"}
{"ts":"2026-12-01T09:20:00+00:00","kind":"agent-start","actor":"a2","text":"Review the schema","model":"haiku","role":"reviewer"}
{"ts":"2026-12-01T09:25:00+00:00","kind":"agent-end","actor":"a2","text":"two issues","status":"fail"}
{"ts":"2026-12-01T09:30:00+00:00","kind":"decision","actor":"main","text":"Use <b>D1</b>"}
{"ts":"2026-12-01T09:40:00+00:00","kind":"commit","actor":"main","text":"feat: schema","link":"docs/schema.md"}
EOF
for i in 01 02 03 04 05 06 07 08 09 10 11 12; do notify "note-$i" --from nightly --brain alpha; done
notify "disk nearly full" --urgent --href https://example.com/x --from backup
printf '[instance]\nschema = 1\n\n[[console.link]]\nname = "Docs"\nurl = "https://example.com/docs"\n\n[[console.link]]\nname = "Bad"\nurl = "javascript:alert(1)"\n' > "$CC_HOME/instance.toml"
HOST="$(PYTHONPATH="$ROOT/lib" python3 -c 'import cc; print(cc.host())')"
# shellcheck disable=SC2016
printf -- '---\nhost: %s\nrole: test\n---\n# the record\n\n## Brew (checked)\n\n- `git`\n- `jq`\n\n## Listening ports (checked)\n\n- `sshd:22`\n' "$HOST" > "$CC_HOME/machines/$HOST.md"
mkdir -p "$WORK/stub"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/opener.log"\n' "$WORK" > "$WORK/stub/opener"
chmod +x "$WORK/stub/opener"
summary() { printf '{"schema": "summary/1", "name": "map-check", "generated": "%s", "fresh_for": 86400, "counts": %s, "errors": %s}\n' "$1" "$2" "$3" > "$CC_STATE/summary/map-check.json"; }
mkdir -p "$CC_STATE/summary"

printf '\n(1) state, with no server\n'
run console state --json
check_exit 0 $?
is "$(jq -r '.brains | map(.name) | join(",")' "$OUT")" "claude-computer,alpha,beta" "the instance, then the registered brains"
is "$(jq -r '.brains[1].dashboard.group' "$OUT")" "waiting" "alpha's dashboard is waiting on you"
is "$(jq -r '.brains[1].dashboard.questions | map(.id) | join(",")' "$OUT")" "q-hold,q-prop" "open questions: not the applied, parked or answered ones"
is "$(jq -r '.brains[1].dashboard.parked' "$OUT")" "1" "one parked"
is "$(jq -r '.brains[2].dashboard.status' "$OUT")" "missing" "beta has no dashboard"
is "$(jq -r '.brains[0].tasks.status' "$OUT")" "missing" "the instance has no TASKS.md: missing, not empty"
is "$(jq -r '.mac.map_check.status' "$OUT")" "missing" "no map-check summary: missing, not zero"
is "$(jq -r '.notify.entries | length' "$OUT")" "10" "the last 10 notes"
is "$(jq -r '.links.items | map(.name) | join(",")' "$OUT")" "Docs" "links: the http one only"
is "$(jq -r '.links.status' "$OUT")" "broken" "links: the bad one is reported"
cp "$OUT" "$WORK/state-cli.json"
run console state
check_exit 0 $?
says "alpha: tasks ok"
run console --help
check_exit 0 $?
run console bogus
check_exit 2 $?

printf '\n(2) serve, and every page\n'
console serve > "$WORK/server.log" 2>&1 &
SERVER_PID=$!
n=0
until curl -s -o /dev/null --max-time 2 "$BASE/state.json" || [ "$n" -ge 100 ]; do n=$((n + 1)); sleep 0.1; done
kill -0 "$(cut -d' ' -f1 "$CC_STATE/console.pid" 2> /dev/null)" 2> /dev/null && ok "the pid file names a live server" || bad "no live pid in the pid file"
get /
code_is 200 "/"
says "Waiting on you"
says "needs your answer"
says "Proposed default:"
says "ship Friday"
says "Rename the repo?"
lacks "Use tabs?"
lacks "Old question?"
lacks "Move the docs?"
says "1 question parked"
lacks "arrive in the next release"
says 'data-do="question.answer"'
says "Work on this"
says "ship it"
says "due 2026-12-02"
says "Alpha task"
says "1 of 2 tasks done"
says "no dashboard"
says "Latest notes"
says "note-12"
says "note-04"
lacks "note-03"
says "urgent"
says "disk nearly full"
says 'href="https://example.com/docs"'
lacks "javascript:alert"
says "Not checked: map-check has not run on this Mac."
says 'aria-current="page">Home'
for page in Home Tasks "This Mac"; do says ">$page</a>"; done
lacks ">Dashboards</a>"
says 'aria-label="Sessions, 2 questions waiting"'
says '<span class="badge">2</span>'
get /sessions
code_is 200 "/sessions"
says "Waiting on you"
says "2 questions waiting"
get /tasks
code_is 200 "/tasks"
says "alpha"
says "2 now"
get /tasks/alpha
code_is 200 "/tasks/alpha"
for s in Now Next Later Done; do says ">$s<"; done
says "later thing"
says "one day"
says "done 2026-11-01"
says "$(python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$WORK/alpha/TASKS.md")"
get /tasks/claude-computer
code_is 200 "/tasks/claude-computer (no TASKS.md)"
says "missing"
get /mac
code_is 200 "/mac"
says "Brew"
says "Listening ports"
says "Not checked"
get /state.json
code_is 200 "/state.json"
hsays "application/json"
is "$(jq -S . "$OUT" | cksum)" "$(jq -S . "$WORK/state-cli.json" | cksum)" "/state.json is what state --json prints"
get /nope
code_is 404 "an unknown page"
says "Not found"
says 'aria-label="Console"' # the 404 page keeps the nav
get /sessions/
code_is 200 "a trailing slash"
get "/?x=1"
code_is 200 "a query string"
get /favicon.ico
code_is 204 "favicon"

printf '\n(3) the safety rules\n'
get / -H 'Host: evil.example'
code_is 421 "a foreign Host"
get / -H "Host: 127.0.0.1:1"
code_is 421 "a wrong port in Host"
get / -H "Host: evil.example:$PORT"
code_is 421 "a foreign Host with the right port"
get / -H "Host: localhost:$PORT"
code_is 200 "localhost:<port> is fine"
get / -H 'Host:'
code_is 421 "an empty Host"
for m in POST PUT DELETE PATCH OPTIONS; do
  get / -X "$m"
  code_is 405 "$m"
done
hsays "Allow: GET, HEAD"
get /tasks/alpha -X POST -d 'x=1'
code_is 405 "POST with a body"
get / -X POST -H 'Host: evil.example'
code_is 421 "Host is checked before the method"
is "$(python3 -I - "$PORT" << 'PY'
import http.client, sys
c = http.client.HTTPConnection("127.0.0.1", int(sys.argv[1]), timeout=10)
c.request("HEAD", "/")
r = c.getresponse()
print(r.status, len(r.read()), int(r.getheader("Content-Length")) > 0)
PY
)" "200 0 True" "HEAD / is 200 with the length and no body"
get / -H "Origin: https://evil.example"
hlacks "access-control"
hsays "Content-Security-Policy: default-src 'none'"
hsays "connect-src 'self'"   # the buttons' fetch to /act; without it every action fails in a browser
hsays "X-Content-Type-Options: nosniff"
hsays "Referrer-Policy: no-referrer"
hsays "Cache-Control: no-store"
hlacks "unsafe-inline"
hlacks "unsafe-eval"
hlacks "http://"
hlacks "https://"
# the one inline <style> is allowed by its hash and nothing else is inline
python3 -I - "$OUT" "$HDR" << 'PY' > "$WORK/hash.txt" 2>&1
import base64, hashlib, re, sys
body = open(sys.argv[1], encoding="utf-8").read()
hdr = open(sys.argv[2], encoding="utf-8").read()
styles = re.findall(r"<style>(.*?)</style>", body, re.S)
assert len(styles) == 1, f"{len(styles)} style blocks"
want = "'sha256-" + base64.b64encode(hashlib.sha256(styles[0].encode()).digest()).decode() + "'"
assert f"style-src {want};" in hdr, "the CSP does not carry the style's hash"
scripts = re.findall(r"<script(?:\s[^>]*)?>(.*?)</script>", body, re.S)
assert len(scripts) == 1, f"{len(scripts)} scripts"
assert "<script src" not in body.lower(), "a script is loaded from a file"
swant = "'sha256-" + base64.b64encode(hashlib.sha256(scripts[0].encode()).digest()).decode() + "'"
assert f"script-src {swant};" in hdr, "the CSP does not carry the script's hash"
assert re.search(r"(?i)\son[a-z]+=", body) is None, "an inline event handler"
assert " style=" not in body, "the page has an inline style attribute"
assert re.search(r"(?i)\b(src|href)=[\"']?https?://[^\"']*\.(js|css|png|gif|svg)", body) is None, "a page loads an outside file"
print("ok")
PY
is "$(cat "$WORK/hash.txt")" "ok" "the inline style and the one script are allowed by their hash; no handler attribute, no style attribute, no outside file"

printf '\n(4) no path traversal\n'
for p in /tasks/../x /tasks/..%2Fx /tasks/%2e%2e%2f%2e%2e%2fetc%2fpasswd /tasks/..%2F..%2F..%2Fetc%2Fpasswd /tasks/%2Fetc%2Fpasswd \
  /dashboards/../../etc/passwd /dashboards/..%2F..%2Fetc%2Fpasswd /dashboards/%2Fetc%2Fpasswd /dashboards/unknown /tasks/unknown \
  /../../../etc/passwd /%2e%2e/%2e%2e/etc/passwd //evil.example/x /tasks/alpha/extra /dashboards/alpha/../beta /tasks/alpha%00 /tasks/%00 \
  /sessions/..%2Fx /sessions/%2Fetc%2Fpasswd /sessions/alpha/../beta /sessions/alpha/board/x /sessions/unknown /sessions/unknown/board \
  /sessions/alpha/..%2F..%2Fetc%2Fpasswd /sessions/alpha/nope /sessions/../../etc/passwd /sessions/%2e%2e/%2e%2e/etc/passwd; do
  get "$p"
  case "$CODE" in 404 | 400) ok "$p -> $CODE" ;; *) bad "$p -> $CODE" ;; esac
  grep -q 'root:' "$OUT" && bad "$p leaked a file"
done
get /tasks/beta
code_is 200 "a registered brain by its exact name"
get /tasks/ALPHA
code_is 404 "names are exact"

printf '\n(5) the Board: a dashboard page, as it is, under the console'"'"'s bars\n'
get /dashboards/alpha
code_is 301 "/dashboards/alpha moves"
hsays "Location: /sessions/alpha/board"
get /sessions/alpha/board
code_is 200 "/sessions/alpha/board"
# the page's own text is unchanged: the console only adds whole blocks (a style block, the bars and the tiles)
python3 -I - "$OUT" "$WORK/alpha/.dashboard/index.html" << 'PY' > "$WORK/hash.txt" 2>&1
import difflib, sys
got = open(sys.argv[1], encoding="utf-8").read()
orig = open(sys.argv[2], encoding="utf-8").read()
ops = [o for o in difflib.SequenceMatcher(None, orig, got, autojunk=False).get_opcodes() if o[0] != "equal"]
assert ops and all(o[0] == "insert" for o in ops), [o[0] for o in ops]
print("ok")
PY
is "$(cat "$WORK/hash.txt")" "ok" "every byte of the dashboard page is there; the console only inserted"
says 'aria-current="page">Board</a>'
says "<h1 class=\"title\">Alpha task</h1>"
hsays "script-src 'sha256-"
hlacks "unsafe-inline"
hsays "frame-ancestors 'none'"
hlacks "access-control"
python3 -I - "$OUT" "$HDR" << 'PY' > "$WORK/hash.txt" 2>&1
import base64, hashlib, re, sys
body = open(sys.argv[1], encoding="utf-8").read()
hdr = open(sys.argv[2], encoding="utf-8").read()
for tag in ("script", "style"):
    for block in re.findall(rf"<{tag}(?:\s[^>]*)?>(.*?)</{tag}>", body, re.S):
        h = "'sha256-" + base64.b64encode(hashlib.sha256(block.encode()).digest()).decode() + "'"
        assert h in hdr, f"the header does not allow the page's {tag}"
print("ok")
PY
is "$(cat "$WORK/hash.txt")" "ok" "the header allows the page's own script and the styles by hash"
get /dashboards/beta
code_is 301 "an old address for a registered brain moves, whether or not it has a page"
get /dashboards/unknown
code_is 404 "an old address for a name that is no brain is not a redirect"
get /dashboards
code_is 301 "/dashboards moves"
hsays "Location: /sessions"
get "/dashboards?x=1"
code_is 301 "/dashboards with a query"
hsays "Location: /sessions?x=1"
get "/dashboards/alpha?a=b"
code_is 301 "/dashboards/alpha with a query"
hsays "Location: /sessions/alpha/board?a=b"
get /sessions/beta/board
code_is 200 "a brain with no dashboard page: the Board says so"
says "no dashboard"
says 'aria-current="page">Board</a>'
get /sessions/claude-computer/board
code_is 200 "the instance with no dashboard page"
says "no dashboard"
# a dashboard page that is a link out of the brain's folder is not followed
mkdir -p "$WORK/beta/.dashboard"
printf 'outside the folder\n' > "$WORK/outside.html"
ln -s "$WORK/outside.html" "$WORK/beta/.dashboard/index.html"
get /sessions/beta/board
code_is 200 "a symlink out of the folder"
lacks "outside the folder"
says "no dashboard"
rm -f "$WORK/beta/.dashboard/index.html"

printf '\n(6) blocks that are not ok show their status\n'
# groups: waiting -> live -> earlier
edit_json "$AS" '.questions |= map(select(.id != "q-hold" and .id != "q-prop"))'
get /sessions
says "Quiet today"
lacks "Waiting on you"
edit_json "$AS" '.updated = "2026-11-20T10:00:00+00:00"'
get /sessions
says ">alpha</a>"   # its log is from today, so it is still quiet today
says "6 events today"
get /
says "Nothing is waiting on you."
# a dashboard that cannot be read
printf '{ not json' > "$WORK/beta/.dashboard/state.json"
get /
code_is 200 "/ with a broken dashboard"
says "its questions were not read"
says "broken"
get /sessions
code_is 200 "/sessions with a broken dashboard"
says "Could not be read"
says ">beta</a>"
printf '{"version": 2, "title": "x"}\n' > "$WORK/beta/.dashboard/state.json"
get /sessions
says "newer version"
rm -f "$WORK/beta/.dashboard/state.json"
# no dashboard at all is never "nothing waiting"
mv "$WORK/alpha/.dashboard" "$WORK/alpha-dash"
get /
says "no dashboard could be read, so no question was listed"
lacks "Nothing is waiting on you."
mv "$WORK/alpha-dash" "$WORK/alpha/.dashboard"
# a TASKS.md with a bad line is still read; the problem is counted
printf '## Now\n- [] bad box\n- [ ] fine\n' > "$WORK/beta/TASKS.md"
get /tasks/beta
code_is 200 "/tasks/beta"
says "fine"
says "did not understand"
# the registry
printf '\n[[brain]]\nname = "alpha"\npath = "%s"\n' "$WORK/alpha" >> "$CC_HOME/brains.toml"
get /
code_is 200 "/ with a broken brains.toml"
says "brains.toml"
says "broken"
get /tasks
says "brains.toml"
printf '[[brain]]\nname = "ghost"\npath = "%s/not-here"\n' "$WORK" > "$CC_HOME/brains.toml"
get /
code_is 200 "/ with a brain whose folder is gone"
says "ghost"
# the notify log: one bad line
printf 'not json\n' >> "$CC_STATE/notify.jsonl"
get /
says "notify.jsonl"
says "bad line"
says "note-12"
rm -f "$CC_STATE/notify.jsonl"
get /
says "nothing has been sent yet"
# the links file
printf '[instance\n' > "$CC_HOME/instance.toml"
get /
code_is 200 "/ with a broken instance.toml"
says "instance.toml"
rm -f "$CC_HOME/instance.toml"
get /
says "instance.toml"
# the machine record
printf 'no front matter\n' > "$CC_HOME/machines/$HOST.md"
get /mac
code_is 200 "/mac with a broken record"
says "broken"
rm -f "$CC_HOME/machines/$HOST.md"
get /mac
code_is 200 "/mac with no record"
says "missing"
# a summary: stale, errors, a partial run, broken, newer
summary "2026-12-01T11:00:00+00:00" '{"drift": 2, "drift_brew": 2, "drift_ports": 0, "security_fail": 0, "sections": 10, "sections_total": 10}' '[]'
get /
says "2 drift items; security ok"
get /mac
says "brew"
says "2 drift"
summary "2026-12-01T11:00:00+00:00" '{"drift": 0, "drift_ports": 0, "sections": 2, "sections_total": 10}' '[]'
get /
says "No drift in 2 of 10 sections; security not checked"
summary "2026-12-01T11:00:00+00:00" '{"drift": 0, "sections": 10, "sections_total": 10, "security_fail": 1}' '["brew: Error: boom"]'
get /
says "1 FAIL"
says "1 section could not be checked"
get /mac
says "brew: Error: boom"
summary "2026-11-01T11:00:00+00:00" '{"drift": 0, "sections": 10, "sections_total": 10, "security_fail": 0}' '[]'
get /
says "stale"
says "fresh for 86400 s"
printf '{"schema": "summary/1", "name": "map-check", "generated": "never", "fresh_for": 5, "counts": {}, "errors": []}\n' > "$CC_STATE/summary/map-check.json"
get /
code_is 200 "/ with a broken summary"
says "broken"
lacks "No drift"
printf '{"schema": "summary/9"}\n' > "$CC_STATE/summary/map-check.json"
get /mac
says "newer version"
rm -f "$CC_STATE/summary/map-check.json"
is "$(grep -c Traceback "$WORK/server.log")" "0" "no page raised"

printf '\n(7) escaping\n'
edit_json "$AS" '.questions += [{"id": "q-x", "text": "Pick the <script>alert(1)</script> release?", "default_state": "hold", "since": "2026-12-01T09:00:00+00:00"}] | .title = "A <b>bold</b> title"'
printf '[[brain]]\nname = "alpha"\npath = "%s"\n' "$WORK/alpha" > "$CC_HOME/brains.toml"
get /
says "&lt;script&gt;alert(1)&lt;/script&gt;"
lacks "<script>alert"
says "A &lt;b&gt;bold&lt;/b&gt; title"
lacks "<b>bold"

printf '\n(8) the map-check summary the console reads\n'
rm -f "$CC_STATE/summary/map-check.json"
run map-check --only vscode,secrets
check_exit 5 $?
printf -- '---\nhost: %s\n---\n# the record\n' "$HOST" > "$CC_HOME/machines/$HOST.md"
run map-check --only vscode,secrets
rc=$?
case "$rc" in 0 | 1) ok "map-check ran (exit $rc)" ;; *) bad "map-check exit $rc: $(head -c 300 "$OUT")" ;; esac
f="$CC_STATE/summary/map-check.json"
[ -f "$f" ] && ok "summary/map-check.json is written" || bad "no summary written"
is "$(jq -r '[.schema, .name, .fresh_for, .errors] | tojson' "$f")" '["summary/1","map-check",86400,[]]' "schema, name, fresh_for 86400, no errors"
is "$(jq -r '.counts | [.sections, .sections_total, has("drift_vscode"), has("drift_secrets"), has("drift")] | tojson' "$f")" '[2,10,true,true,true]' "counts: sections run, total, drift per section"
is "$(jq -r '.counts | has("drift_brew")' "$f")" "false" "a section that did not run has no count: not checked is never zero"
rm -f "$f"
run map-check --host nobody --only vscode
check_exit 5 $?
[ ! -e "$f" ] && ok "no machine file: nothing written" || bad "a summary was written with no record"
printf -- '---\nhost: nobody\n---\n# the record\n' > "$CC_HOME/machines/nobody.md"
run map-check --host nobody --only vscode
[ ! -e "$f" ] && ok "a run against another machine's record does not write this Mac's summary" || bad "wrote a summary for another host"
# its output and exit codes are unchanged: the same final line as before
run map-check --host nobody --only secrets
says "[nobody] no drift; security ok"
run map-check --host nobody --only bogus
check_exit 2 $?

printf '\n(8b) the fleet pack'"'"'s Machines list, from summary/fleet.json alone\n'
rm -f "$CC_STATE/summary/fleet.json" "$CC_HOME/packs.toml"
get /mac
lacks "Machines"
run console state --json
is "$(jq -r '.mac.machines' "$OUT")" "null" "the pack is off: no Machines in the state"
printf 'enabled = ["fleet"]\n' > "$CC_HOME/packs.toml"
get /mac
code_is 200 "/mac with the fleet pack on and no summary"
says "Machines"
says "Not checked: no"
run console state --json
is "$(jq -r '.mac.machines.status' "$OUT")" "missing" "no fleet summary: missing, not an empty list"
printf -- '---\nhost: box1\nrole: <i>build</i> server\n---\n# box1\n' > "$CC_HOME/machines/box1.md"
printf -- '---\nhost: box2\nrole: nas\n---\n# box2\n' > "$CC_HOME/machines/box2.md"
fleet_summary() { printf '{"schema": "summary/1", "name": "fleet", "generated": "%s", "fresh_for": 86400, "counts": %s, "errors": %s}\n' "$1" "$2" "$3" > "$CC_STATE/summary/fleet.json"; }
fleet_summary "2026-12-01T11:00:00+00:00" '{"hosts": 4, "reachable.box1": 1, "probed.box1": 1796122800, "drift.box1": 0, "notchecked.box1": 8, "reachable.box2": 0, "probed.box2": 1796122800, "drift.box2": -1, "notchecked.box2": 0, "reachable.box3": -1, "probed.box3": 0, "drift.box3": -1, "reachable.../etc": 1, "probed.../etc": 0, "drift.../etc": 0}' '["box2: not reachable over ssh"]'
get /mac
code_is 200 "/mac with a fleet summary"
says "3 machines"
says "No drift in jobs and ports; 8 sections not checked"
says "unreachable"
says "not checked"
says "never probed"
says "Drift not checked: "
says "&lt;i&gt;build&lt;/i&gt; server"
lacks "<i>build"
lacks "/etc"
run console state --json
is "$(jq -r '.mac.machines.hosts | map(.host + "=" + .reachable) | join(",")' "$OUT")" "box1=yes,box2=no,box3=not checked" "hosts and reachability, and the path-like name is dropped"
is "$(jq -r '.mac.machines.hosts[2].record' "$OUT")" "missing" "a host with no record says so"
fleet_summary "2026-11-01T11:00:00+00:00" '{"reachable.box1": 1, "probed.box1": 1796122800, "drift.box1": 2, "notchecked.box1": 0}' '[]'
get /mac
says "stale"
says "2 drift items in jobs and ports"
printf '{"schema": "summary/9"}\n' > "$CC_STATE/summary/fleet.json"
get /mac
says "newer version"
rm -f "$CC_STATE/summary/fleet.json" "$CC_HOME/packs.toml" "$CC_HOME/machines/box1.md" "$CC_HOME/machines/box2.md"
is "$(grep -c Traceback "$WORK/server.log")" "0" "no page raised"

printf '\n(9) open and stop\n'
run console stop
check_exit 0 $?
says "stopped"
wait "$SERVER_PID" 2> /dev/null
SERVER_PID=""
[ ! -e "$CC_STATE/console.pid" ] && ok "the pid file is gone" || bad "pid file left"
curl -s --max-time 2 -o /dev/null "$BASE/" && bad "something still answers" || ok "nothing answers on the port"
run console stop
check_exit 0 $?
says "not running"
CC_CONSOLE_OPENER="$WORK/stub/opener"
export CC_CONSOLE_OPENER
run console open
check_exit 0 $?
says "started and opened $BASE/"
says "start page"
is "$(cat "$WORK/opener.log")" "$BASE/" "the opener got the URL"
is "$(cut -d' ' -f2 "$CC_STATE/console.pid")" "$PORT" "the pid file names the port"
get /
code_is 200 "the detached server answers"
run console open tasks/alpha
check_exit 0 $?
lacks "start page"
says "opened $BASE/tasks/alpha"
is "$(tail -1 "$WORK/opener.log")" "$BASE/tasks/alpha" "the opener got the page"
lacks "started and"
run console open ../etc
check_exit 2 $?
run console open nowhere
check_exit 2 $?
run console open tasks/a/b
check_exit 2 $?
run console open mac
check_exit 0 $?
is "$(tail -1 "$WORK/opener.log")" "$BASE/mac" "open mac"
run console open dashboards
check_exit 0 $?
is "$(tail -1 "$WORK/opener.log")" "$BASE/sessions" "the old name dashboards opens Sessions"
run console open dashboards/alpha
check_exit 0 $?
is "$(tail -1 "$WORK/opener.log")" "$BASE/sessions/alpha/board" "dashboards/<brain> opens its Board"
run console open sessions/alpha
is "$(tail -1 "$WORK/opener.log")" "$BASE/sessions/alpha" "open a brain's Overview"
run console open sessions/alpha/plan
is "$(tail -1 "$WORK/opener.log")" "$BASE/sessions/alpha/plan" "open a brain's Plan"
run console open sessions/alpha/live
is "$(tail -1 "$WORK/opener.log")" "$BASE/sessions/alpha/live" "open a brain's Live"
run console open tasks/alpha/plan
check_exit 2 $?
run console open mac/plan
check_exit 2 $?
run console open sessions/a/b/c
check_exit 2 $?
CC_CONSOLE_OPENER="$WORK/stub/none" run console open
check_exit 3 $?
says "$BASE/"
run console stop
check_exit 0 $?
says "stopped"
sleep 0.3
curl -s --max-time 2 -o /dev/null "$BASE/" && bad "something still answers after stop" || ok "stopped: nothing answers"
[ ! -e "$CC_STATE/console.pid" ] && ok "the pid file is gone" || bad "pid file left"
# a stale pid file is cleaned, not obeyed
printf '999999 %s\n' "$PORT" > "$CC_STATE/console.pid"
run console stop
check_exit 0 $?
says "stale pid file"
# the server logs no traceback
is "$(grep -c Traceback "$CC_STATE/console.log")" "0" "the detached server's log has no traceback"
CC_CONSOLE_PORT=abc run console open
check_exit 2 $?

printf '\n(10) a port that is not the console\n'
python3 -m http.server "$PORT2" --bind 127.0.0.1 > /dev/null 2>&1 &
OTHER_PID=$!
n=0
until curl -s -o /dev/null --max-time 2 "http://127.0.0.1:$PORT2/" || [ "$n" -ge 100 ]; do n=$((n + 1)); sleep 0.1; done
CC_CONSOLE_PORT="$PORT2" run console open
check_exit 1 $?
says "not as the console"
[ ! -s "$WORK/opener.log.none" ] && ok "no browser was opened" || bad "opened anyway"
CC_CONSOLE_PORT="$PORT2" run console stop
check_exit 1 $?
says "not touching it"
CC_CONSOLE_PORT="$PORT2" run console serve
check_exit 1 $?
says "cannot listen"
kill "$OTHER_PID" 2> /dev/null
OTHER_PID=""

# ---------------------------------------------------------------- actions, sessions and the login job
# A second throwaway instance (H2, S2, W2) and its own server, so the cases above keep their fixtures. The
# stand-ins for herdr, tmux, ccusage, claude, the opener, the editor and launchctl read their answers from
# files in $WORK, so a case changes what they say between two requests.
H2="$WORK/home2"
S2="$WORK/state2"
W2="$WORK/w2"
S3="$WORK/state3"
PORT3="$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')"
PORT4="$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')"
BASE3="http://127.0.0.1:$PORT3"
SERVER3_PID=""
SERVER4_PID=""
mkdir -p "$H2" "$S2" "$S3" "$W2/alpha" "$W2/beta" "$WORK/fakehome"
# shellcheck disable=SC2016
{
  printf '#!/bin/sh\nprintf "CALL\\n" >> "%s/herdr.log"\nfor a in "$@"; do printf "  [%%s]\\n" "$a" >> "%s/herdr.log"; done\n' "$WORK" "$WORK"
  printf 'case "$1 $2" in\n'
  printf '  "agent list") [ -f "%s/herdr.agents" ] && cat "%s/herdr.agents" || exit 1 ;;\n' "$WORK" "$WORK"
  printf '  "tab create") echo %s ;;\n' "'{\"result\":{\"root_pane\":{\"pane_id\":\"w1:p9\"},\"tab\":{\"tab_id\":\"w1:t9\"}}}'"
  printf '  "agent wait") [ -f "%s/herdr.notready" ] && exit 1 || exit 0 ;;\n' "$WORK"
  printf 'esac\nexit 0\n'
} > "$WORK/stub/herdr"
# shellcheck disable=SC2016
{
  printf '#!/bin/sh\nprintf "CALL\\n" >> "%s/tmux.log"\nfor a in "$@"; do printf "  [%%s]\\n" "$a" >> "%s/tmux.log"; done\n' "$WORK" "$WORK"
  printf 'case "$1" in\n'
  printf '  list-sessions) [ -f "%s/tmux.up" ] && exit 0 || exit 1 ;;\n' "$WORK"
  printf '  list-panes) cat "%s/tmux.panes" ;;\n' "$WORK"
  printf '  new-window) echo %%7 ;;\n'
  printf 'esac\nexit 0\n'
} > "$WORK/stub/tmux"
# shellcheck disable=SC2016
printf '#!/bin/sh\n[ -f "%s/ccusage.json" ] && cat "%s/ccusage.json" || exit 1\n' "$WORK" "$WORK" > "$WORK/stub/ccusage"
printf '#!/bin/sh\nexit 0\n' > "$WORK/stub/claude"
# shellcheck disable=SC2016
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/opener2.log"\n' "$WORK" > "$WORK/stub/opener2"
# shellcheck disable=SC2016
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/editor.log"\n' "$WORK" > "$WORK/stub/editor"
# shellcheck disable=SC2016
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/launchctl.log"\n' "$WORK" > "$WORK/stub/launchctl"
chmod +x "$WORK"/stub/*
printf '[[brain]]\nname = "alpha"\npath = "%s/alpha"\n\n[[brain]]\nname = "beta"\npath = "%s/beta"\n' "$W2" "$W2" > "$H2/brains.toml"
printf '## Now\n- [ ] ship it 📅 2026-12-02 #web\n- [ ] second thing\n\n## Next\n- [ ] later thing\n\n## Later\n- [ ] one day #idea\n\n## Done\n- [x] old ✅ 2026-11-01\n' > "$W2/alpha/TASKS.md"
cp "$W2/alpha/TASKS.md" "$WORK/alpha-tasks.orig"
printf '## Now\n- [ ] only\n' > "$W2/beta/TASKS.md"
h2() { CC_HOME="$H2" CC_STATE="$S2" "$@"; }
h2 dashboard --dir "$W2/alpha" init "Alpha task" --task one=First > /dev/null 2>&1
h2 dashboard --dir "$W2/alpha" question q-hold "Ship on Friday?" --default "yes" --hold > /dev/null 2>&1
h2 dashboard --dir "$W2/alpha" question q-prop "Rename the repo?" --default "keep the name" > /dev/null 2>&1
h2 dashboard --dir "$W2/alpha" question q-nodef "Which colour?" --hold > /dev/null 2>&1
h2 dashboard --dir "$W2/alpha" question q-park "Move the docs?" --default "no" --hold > /dev/null 2>&1
h2 dashboard --dir "$W2/alpha" question q-drop "Old idea?" --hold > /dev/null 2>&1
H2STATE="$W2/alpha/.dashboard/state.json"
# every tool the server might call is a stand-in; the real herdr, tmux, claude and launchctl are never run
CC_HOME="$H2" CC_STATE="$S2" CC_CONSOLE_PORT="$PORT3" CC_SESSIONS_HERDR="$WORK/stub/herdr" CC_SESSIONS_TMUX="$WORK/stub/tmux" \
  CC_SESSIONS_CCUSAGE="$WORK/stub/ccusage" CC_SESSIONS_CLAUDE="$WORK/stub/claude" CC_CONSOLE_OPENER="$WORK/stub/opener2" \
  CC_CONSOLE_EDITOR="$WORK/stub/editor" console serve > "$WORK/server3.log" 2>&1 &
SERVER3_PID=$!
n=0
until curl -s -o /dev/null --max-time 2 "$BASE3/state.json" || [ "$n" -ge 100 ]; do n=$((n + 1)); sleep 0.1; done
TOKEN2="$(cat "$S2/console.token" 2> /dev/null)"
BASE2="$BASE3"

# act 'JSON': POST /act to the second server. A_ORIGIN, A_TOKEN and A_TYPE replace the right header when set (to empty: left out)
act() {
  CODE="$(curl -s --max-time 30 -D "$HDR" -o "$OUT" -w '%{http_code}' -X POST -H "Content-Type: ${A_TYPE-application/json}" \
    -H "Origin: ${A_ORIGIN-$BASE2}" -H "X-Console-Token: ${A_TOKEN-$TOKEN2}" --data-binary "$1" "$BASE2/act")"
}
get3() { p="$1"; shift; CODE="$(curl -s --path-as-is --max-time 10 -D "$HDR" -o "$OUT" -w '%{http_code}' "$@" "$BASE3$p")"; }
aok() { if [ "$CODE" = 200 ] && [ "$(jq -r .ok "$OUT")" = true ]; then ok "$1"; else bad "$1: $CODE $(head -c 300 "$OUT")"; fi; }
refused() { if [ "$CODE" = "$1" ] && [ "$(jq -r .ok "$OUT" 2> /dev/null)" = false ]; then ok "$2 -> $1"; else bad "$2: want $1, got $CODE ($(head -c 200 "$OUT"))"; fi; }
qget() { jq -r --arg id "$1" ".questions[] | select(.id == \$id) | $2" "$H2STATE"; }
tsha() { sha256sum "$W2/${1:-alpha}/TASKS.md" 2> /dev/null | cut -d' ' -f1 || shasum -a 256 "$W2/${1:-alpha}/TASKS.md" | cut -d' ' -f1; }
undo_of() { jq -c '.undo' "$OUT"; }

printf '\n(11) /act is shut to anything but the console'"'"'s own page\n'
[ -n "$TOKEN2" ] && ok "the server made a token" || bad "no token in $S2/console.token"
if [ "$(uname -s)" = Darwin ]; then mode="$(stat -f '%Lp' "$S2/console.token")"; else mode="$(stat -c '%a' "$S2/console.token")"; fi
is "$mode" "600" "the token file is mode 0600"
is "${#TOKEN2}" "64" "the token is 64 hex characters"
get3 /
says_page() { if grep -qF -- "$1" "$OUT"; then ok "page says: $1"; else bad "page lacks '$1'"; fi; }
says_page "<meta name=\"console-token\" content=\"$TOKEN2\">"
CTRL="$WORK/state-before.txt"
cksum "$H2STATE" "$W2/alpha/TASKS.md" > "$CTRL"
Q='{"do":"question.accept","args":{"brain":"alpha","id":"q-prop"}}'
A_TOKEN="" act "$Q"
refused 403 "no token"
A_TOKEN="0000" act "$Q"
refused 403 "a wrong token"
A_TOKEN="$(printf '%s' "$TOKEN2" | tr '0-9a-f' '1-9a-f0')" act "$Q"
refused 403 "a token that is nearly right"
A_ORIGIN="https://evil.example" act "$Q"
refused 403 "a foreign Origin"
A_ORIGIN="http://127.0.0.1:1" act "$Q"
refused 403 "the wrong port in Origin"
A_ORIGIN="http://localhost:$PORT3" act "$Q"
refused 403 "an Origin that is not the Host the request used"
A_ORIGIN="" act "$Q"
refused 403 "no Origin"
A_TYPE="text/plain" act "$Q"
refused 415 "text/plain"
A_TYPE="application/x-www-form-urlencoded" act "$Q"
refused 415 "a form post"
python3 -c 'import json; print(json.dumps({"do": "question.answer", "args": {"brain": "alpha", "id": "q-prop", "text": "x" * 100000}}))' > "$WORK/big.json"
act "@$WORK/big.json"
refused 413 "a body over 64 KB"
act '{ not json'
refused 400 "a body that is not JSON"
act '[1,2]'
refused 400 "a body that is not an object"
act '{"do":"question.accept","args":{"brain":"alpha","id":"q-prop"},"extra":1}'
refused 400 "an extra top-level key"
act '{"do":"rm.everything","args":{}}'
refused 400 "an action that is not on the list"
act '{"do":"questions","args":{}}'
refused 400 "a command name is not an action"
act '{"do":"../bin/questions","args":{}}'
refused 400 "a path is not an action"
act '{"do":"question.accept","args":{"brain":"alpha","id":"q-prop","shell":"x"}}'
refused 400 "an argument that action does not take"
act '{"do":"question.accept","args":{"brain":"alpha"}}'
refused 400 "a missing argument"
act '{"do":"question.accept","args":{"brain":"/etc","id":"q-prop"}}'
refused 400 "a brain given as a path"
act '{"do":"question.accept","args":{"brain":".","id":"q-prop"}}'
refused 400 "a brain given as ."
act '{"do":"question.accept","args":{"brain":"alpha","id":"q-prop; rm -rf /"}}'
refused 400 "an id with shell characters"
act '{"do":"tasks.done","args":{"brain":"alpha","sha":"abc","line":1}}'
refused 400 "a checksum that is not one"
act '{"do":"tasks.done","args":{"brain":"alpha","sha":"'"$(tsha)"'","line":"1"}}'
refused 400 "a line that is a string"
act '{"do":"open.folder","args":{"brain":"alpha","path":"/"}}'
refused 400 "open.folder takes no path"
get3 /act
code_is 405 "GET /act"
hsays "Allow: POST"
get3 /act -X PUT -H 'Content-Type: application/json' -d '{}'
code_is 405 "PUT /act"
get3 /act -X POST -H "Host: evil.example" -H "Origin: http://evil.example" -H "X-Console-Token: $TOKEN2" -H 'Content-Type: application/json' -d '{}'
code_is 421 "POST /act with a foreign Host"
get3 / -X POST -H "Origin: $BASE3" -H "X-Console-Token: $TOKEN2" -H 'Content-Type: application/json' -d '{}'
code_is 405 "POST anywhere but /act"
cksum "$H2STATE" "$W2/alpha/TASKS.md" > "$CTRL.after"
is "$(cat "$CTRL.after")" "$(cat "$CTRL")" "none of those changed a file"

printf '\n(12) the questions actions, each with its Undo\n'
act '{"do":"question.answer","args":{"brain":"alpha","id":"q-hold","text":"Yes, on Friday; -- and keep the \"quotes\""}}'
aok "answer"
hsays "Content-Type: application/json"
hlacks "access-control"
is "$(qget q-hold .resolution)" "answered" "answered"
is "$(qget q-hold .answer)" 'Yes, on Friday; -- and keep the "quotes"' "the text arrived as one argument, quotes and dashes intact"
is "$(qget q-hold .answered_via)" "console" "answered via the console"
is "$(jq -r '.undo.do' "$OUT")" "question.reopen" "the undo of an answer is reopen"
act "$(undo_of)"
aok "undo the answer"
is "$(qget q-hold '.resolution // "open"')" "open" "reopened"
is "$(jq -r '.undo' "$OUT")" "null" "a reopen has no undo"
act '{"do":"question.accept","args":{"brain":"alpha","id":"q-prop"}}'
aok "accept"
is "$(qget q-prop .answer)" "keep the name" "the default became the answer"
is "$(jq -r '.undo.do' "$OUT")" "question.reopen" "the undo of accept is reopen"
act "$(undo_of)"
aok "undo the accept"
is "$(qget q-prop '.resolution // "open"')" "open" "reopened"
act '{"do":"question.accept","args":{"brain":"alpha","id":"q-nodef"}}'
refused 422 "accept a question with no default"
act '{"do":"question.park","args":{"brain":"alpha","id":"q-park"}}'
aok "park"
is "$(qget q-park .resolution)" "parked" "parked"
is "$(jq -r '.undo.do' "$OUT")" "question.unpark" "the undo of park is unpark"
act "$(undo_of)"
aok "undo the park"
is "$(qget q-park '.resolution // "open"')" "open" "unparked"
is "$(jq -r '.undo.do' "$OUT")" "question.park" "the undo of unpark is park"
act '{"do":"question.park","args":{"brain":"alpha","id":"q-park"}}'
act '{"do":"question.unpark","args":{"brain":"alpha","id":"q-park"}}'
aok "unpark"
act '{"do":"question.drop","args":{"brain":"alpha","id":"q-drop"}}'
aok "drop"
is "$(qget q-drop .resolution)" "dropped" "dropped"
is "$(jq -r '.undo.do' "$OUT")" "question.reopen" "the undo of drop is reopen"
act "$(undo_of)"
aok "undo the drop"
act '{"do":"question.answer","args":{"brain":"alpha","id":"q-drop","text":"  "}}'
refused 400 "an empty answer"
act '{"do":"question.answer","args":{"brain":"alpha","id":"q-drop","text":"first"}}'
act '{"do":"question.answer","args":{"brain":"alpha","id":"q-drop","text":"second"}}'
refused 422 "answer a question that is already answered"
says "already"
edit_json "$H2STATE" '(.questions[] | select(.id == "q-drop")) += {acked_at: "2026-12-01T11:00:00+00:00"}'
act '{"do":"question.reopen","args":{"brain":"alpha","id":"q-drop"}}'
refused 422 "reopen after the session acted"
says "already acted"
is "$(qget q-drop .answer)" "first" "the answer the session acted on is still there"
act '{"do":"question.accept","args":{"brain":"alpha","id":"nope"}}'
refused 422 "a question that does not exist"
is "$(jq -r '.version' "$H2STATE")" "1" "state.json is still valid"
h2 dashboard --dir "$W2/alpha" check > "$OUT" 2>&1
check_exit 0 $?

printf '\n(13) the tasks actions, each with its Undo\n'
ORIG="$WORK/alpha-tasks.orig"
same() { if cmp -s "$ORIG" "$W2/alpha/TASKS.md"; then ok "$1: TASKS.md is byte for byte as it was"; else bad "$1: TASKS.md differs: $(diff "$ORIG" "$W2/alpha/TASKS.md" | head -5)"; fi; }
get3 /tasks/alpha
code_is 200 "/tasks/alpha"
says_page "data-do=\"tasks.done\""
says_page "data-do=\"tasks.move\""
says_page "data-do=\"tasks.add\""
says_page "data-needs-js hidden"
SHA="$(tsha)"
says_page "$SHA"
act '{"do":"tasks.add","args":{"brain":"alpha","sha":"'"$SHA"'","text":"write the docs #site","section":"Next","due":"2026-12-09"}}'
aok "add"
grep -qF -- '- [ ] write the docs #site 📅 2026-12-09' "$W2/alpha/TASKS.md" && ok "the line is in the file" || bad "no new line: $(cat "$W2/alpha/TASKS.md")"
is "$(jq -r '.undo.do' "$OUT")" "tasks.remove" "the undo of add is remove"
act "$(undo_of)"
aok "undo the add"
same "add, then undo"
SHA="$(tsha)"
act '{"do":"tasks.done","args":{"brain":"alpha","sha":"'"$SHA"'","line":2}}'
aok "done"
grep -qE -- '^- \[x\] ship it 📅 2026-12-02 #web ✅ 2026-12-01$' "$W2/alpha/TASKS.md" && ok "ticked, with today's date from the console's clock" || bad "$(head -3 "$W2/alpha/TASKS.md")"
is "$(jq -r '.undo.do' "$OUT")" "tasks.undone" "the undo of done is undone"
act "$(undo_of)"
aok "undo the done"
same "done, then undo"
SHA="$(tsha)"
act '{"do":"tasks.undone","args":{"brain":"alpha","sha":"'"$SHA"'","line":12}}'
aok "undone on a finished task"
grep -qF -- '- [ ] old' "$W2/alpha/TASKS.md" && ok "unticked, its date removed" || bad "$(tail -2 "$W2/alpha/TASKS.md")"
is "$(jq -r '.undo.do' "$OUT")" "tasks.done" "the undo of undone is done"
is "$(jq -r '.undo.args.on' "$OUT")" "2026-11-01" "…with the date it had"
act "$(undo_of)"
aok "undo the undone"
same "undone, then undo"
SHA="$(tsha)"
act '{"do":"tasks.move","args":{"brain":"alpha","sha":"'"$SHA"'","line":3,"section":"Next"}}'
aok "move"
sed -n '/^## Next/,/^## Later/p' "$W2/alpha/TASKS.md" | grep -qF 'second thing' && ok "it is in Next" || bad "not in Next"
is "$(jq -r '.undo.args.section' "$OUT")" "Now" "the undo of move is a move back"
act "$(undo_of)"
aok "undo the move"
same "move, then undo"
SHA="$(tsha)"
act '{"do":"tasks.edit","args":{"brain":"alpha","sha":"'"$SHA"'","line":2,"text":"ship it now #web"}}'
aok "edit"
grep -qF -- '- [ ] ship it now #web 📅 2026-12-02' "$W2/alpha/TASKS.md" && ok "the text changed, the date stayed" || bad "$(head -3 "$W2/alpha/TASKS.md")"
act "$(undo_of)"
aok "undo the edit"
same "edit, then undo"
SHA="$(tsha)"
act '{"do":"tasks.remove","args":{"brain":"alpha","sha":"'"$SHA"'","line":3}}'
aok "remove"
act "$(undo_of)"
aok "undo the remove (an add)"
grep -qF -- '- [ ] second thing' "$W2/alpha/TASKS.md" && ok "the task is back" || bad "gone"
printf '%s\n' "$ORIG" > /dev/null
cp "$ORIG" "$W2/alpha/TASKS.md"
# a stale checksum is refused, and nothing is written
SHA="$(tsha)"
printf '\n## Later\n- [ ] added by hand\n' >> "$W2/alpha/TASKS.md"
cp "$W2/alpha/TASKS.md" "$WORK/alpha-tasks.edited"
act '{"do":"tasks.done","args":{"brain":"alpha","sha":"'"$SHA"'","line":2}}'
refused 409 "a stale checksum"
says "changed since you opened it; reload"
is "$(jq -r '.stale' "$OUT")" "true" "the answer says stale"
cmp -s "$WORK/alpha-tasks.edited" "$W2/alpha/TASKS.md" && ok "nothing was written" || bad "the file changed"
act '{"do":"tasks.add","args":{"brain":"alpha","sha":"'"$SHA"'","text":"x"}}'
refused 409 "a stale checksum on add"
act '{"do":"tasks.done","args":{"brain":"alpha","sha":"'"$(tsha)"'","line":4}}'
refused 422 "a line that is not a task"
cp "$ORIG" "$W2/alpha/TASKS.md"
act '{"do":"tasks.add","args":{"brain":"alpha","sha":"'"$(tsha)"'","text":"bad 📅 date"}}'
refused 422 "a text that carries a date mark"
act '{"do":"tasks.add","args":{"brain":"alpha","sha":"'"$(tsha)"'","text":"a\nb"}}'
refused 400 "a text with a line break"
act '{"do":"tasks.move","args":{"brain":"alpha","sha":"'"$(tsha)"'","line":2,"section":"Soon"}}'
refused 400 "a section that does not exist"
same "the refusals"

printf '\n(14) open a folder, an editor, a session\n'
act '{"do":"open.folder","args":{"brain":"alpha"}}'
aok "open.folder"
is "$(tail -1 "$WORK/opener2.log")" "$W2/alpha" "the opener got the brain's folder"
is "$(jq -r '.undo' "$OUT")" "null" "no undo for an open"
act '{"do":"open.editor","args":{"brain":"beta"}}'
aok "open.editor"
is "$(tail -1 "$WORK/editor.log")" "$W2/beta" "the editor got the folder"
rm -f "$WORK/herdr.agents" "$WORK/tmux.up"
act '{"do":"session.open","args":{"brain":"alpha","brief":"Work on this: ship it"}}'
refused 422 "session.open with no backend"
says "no session backend"
printf '{"result":{"agents":[]}}\n' > "$WORK/herdr.agents"
: > "$WORK/herdr.log"
# shellcheck disable=SC2016
act '{"do":"session.open","args":{"brain":"alpha","brief":"In the alpha brain: work on this task: ship it -- \"now\" $(touch '"$WORK"'/pwned)"}}'
aok "session.open through herdr"
is "$(jq -r '.undo' "$OUT")" "null" "no undo for a session"
grep -qF '  [tab]' "$WORK/herdr.log" && grep -qF '  [create]' "$WORK/herdr.log" && ok "herdr tab create was called" || bad "no tab create: $(cat "$WORK/herdr.log")"
grep -qF "  [$W2/alpha]" "$WORK/herdr.log" && ok "in the brain's folder" || bad "no folder in the call"
# shellcheck disable=SC2016
grep -qFx '  [In the alpha brain: work on this task: ship it -- "now" $(touch '"$WORK"'/pwned)]' "$WORK/herdr.log" && ok "the brief reached herdr as one argument, unchanged" || bad "the brief was changed: $(tail -4 "$WORK/herdr.log")"
[ ! -e "$WORK/pwned" ] && ok "nothing in the brief ran" || bad "the brief ran a command"
printf '{"result":{"agents":[{"agent":"claude","agent_status":"idle","cwd":"%s","name":"alpha","pane_id":"w1:p1"}]}}\n' "$W2/alpha" > "$WORK/herdr.agents"
act '{"do":"session.open","args":{"brain":"alpha","brief":"again"}}'
refused 422 "a second session in one folder"
says "one session per folder"
act '{"do":"session.open","args":{"brain":"alpha","brief":""}}'
refused 400 "an empty brief"

printf '\n(15) the pages carry their controls\n'
get3 /
code_is 200 "/ on the second server"
says_page 'data-do="question.answer"'
says_page 'data-do="question.accept"'
says_page 'data-do="question.park"'
says_page 'data-do="question.drop"'
says_page 'data-do="session.open"'
says_page 'data-do="open.folder"'
says_page "Work on this"
says_page 'data-needs-js hidden'
python3 -I - "$OUT" "$HDR" "$TOKEN2" << 'PY' > "$WORK/hash2.txt" 2>&1
import base64, hashlib, re, sys
body, hdr = (open(p, encoding="utf-8").read() for p in sys.argv[1:3])
token = sys.argv[3]
scripts = re.findall(r"<script(?:\s[^>]*)?>(.*?)</script>", body, re.S)
assert len(scripts) == 1, len(scripts)
h = "'sha256-" + base64.b64encode(hashlib.sha256(scripts[0].encode()).digest()).decode() + "'"
assert f"script-src {h};" in hdr, "script hash"
assert "unsafe-inline" not in hdr
assert token in body
# no control without the script: every button is inside a hidden block, and the page has no form
assert "<form" not in body
buttons = re.findall(r"<button[^>]*>", body)
assert buttons and all('type="button"' in b for b in buttons)
print("ok")
PY
is "$(cat "$WORK/hash2.txt")" "ok" "one script, by its hash; the token in the page; buttons only inside hidden blocks"
get3 /tasks/beta
says_page "only"

printf '\n(16) the Sessions page\n'
# herdr answering: blocked first, grouped by brain, a folder in no brain under Other folders
printf '{"daily":[{"period":"2026-11-30","totalCost":1.5},{"period":"2026-12-01","totalCost":12.5}]}\n' > "$WORK/ccusage.json"
printf '{"result":{"agents":[
 {"agent":"claude","agent_status":"working","cwd":"%s","name":"beta","pane_id":"w1:p2"},
 {"agent":"claude","agent_status":"idle","cwd":"%s/deeper","name":"alpha-deeper","pane_id":"w1:p3"},
 {"agent":"claude","agent_status":"blocked","cwd":"%s/alpha","name":"alpha","pane_id":"w1:p1"},
 {"agent":"claude","agent_status":"done","cwd":"%s","name":"loose","pane_id":"w1:p4"},
 {"agent":"codex","agent_status":"working","cwd":"%s","name":"not-claude","pane_id":"w1:p5"}]}}\n' "$W2/beta" "$W2/alpha" "$W2" "$WORK/elsewhere" "$W2/alpha" > "$WORK/herdr.agents"
get3 /sessions
code_is 200 "/sessions"
says_page "herdr · 4 sessions"
python3 -I - "$OUT" << 'PY' > "$WORK/order.txt" 2>&1
import re, sys
b = open(sys.argv[1], encoding="utf-8").read()
at = lambda s: b.index(s)
assert at(">Working<") < at(">alpha</a>") < at(">beta</a>") < at(">Outside every brain<"), "Working: the brain with a blocked session first; sessions in no brain last"
row = lambda name: re.search(r'<li class="row"><span class="row-main"><a class="dash-link" href="/sessions/' + name + '">.*?</li>', b, re.S).group(0)
a, be = row("alpha"), row("beta")
assert a.index("blocked") < a.index("idle"), "blocked before idle inside alpha"
assert "working" in be and "blocked" not in be
assert "not-claude" not in b, "only Claude sessions"
assert b.count("blocked</span>") == 1
print("ok")
PY
is "$(cat "$WORK/order.txt")" "ok" "Working: blocked first, a brain's sessions in one row, Claude only"
says_page "elsewhere"
# cost: from ccusage (written above, before the first look), then kept for 60 s
get3 /sessions
# shellcheck disable=SC2016
says_page '$12.50'
printf '{"daily":[{"period":"2026-12-01","totalCost":99.99}]}\n' > "$WORK/ccusage.json"
get3 /sessions
# shellcheck disable=SC2016
if grep -qF '$99.99' "$OUT"; then bad "cost was not cached"; else ok "ccusage's answer is kept for 60 s"; fi
# herdr not answering, tmux is: state unknown, only claude panes
rm -f "$WORK/herdr.agents"
: > "$WORK/tmux.up"
printf '%%1\t%s/alpha\tclaude\t@1\twin-a\n%%2\t%s/beta\tzsh\t@2\twin-b\n%%3\t%s/beta\tclaude\t@3\twin-c\n' "$W2" "$W2" "$W2" > "$WORK/tmux.panes"
get3 /sessions
says_page "tmux · 2 sessions"
says_page "state unknown"
says_page "cannot say whether a session is working or blocked"
lacks_page() { if grep -qF -- "$1" "$OUT"; then bad "page has '$1'"; else ok "page lacks: $1"; fi; }
lacks_page "win-b"
# neither: said, never an empty list that looks like no sessions
rm -f "$WORK/tmux.up"
get3 /sessions
says_page "No session backend"
lacks_page "No Claude session is running"
# a Mac with none of the tools at all
CC_HOME="$H2" CC_STATE="$S3" CC_CONSOLE_PORT="$PORT4" console serve > "$WORK/server5.log" 2>&1 &
SERVER4_PID=$!
n=0
until curl -s -o /dev/null --max-time 2 "http://127.0.0.1:$PORT4/state.json" || [ "$n" -ge 100 ]; do n=$((n + 1)); sleep 0.1; done
CODE="$(curl -s --max-time 10 -o "$OUT" -w '%{http_code}' "http://127.0.0.1:$PORT4/sessions")"
code_is 200 "/sessions on a Mac with nothing"
says "No session backend"
says "Cost not checked: ccusage is not installed"
says 'aria-current="page">Sessions'
kill "$SERVER4_PID" 2> /dev/null
wait "$SERVER4_PID" 2> /dev/null
SERVER4_PID=""
rm -f "$S3/console-watch.json"

printf '\n(17) a tmux window, and a brief that is one argument\n'
: > "$WORK/tmux.up"
: > "$WORK/tmux.panes"
: > "$WORK/tmux.log"
act '{"do":"session.open","args":{"brain":"beta","brief":"-x; echo hi"}}'
aok "session.open through tmux"
grep -qF '  [new-window]' "$WORK/tmux.log" && ok "tmux new-window" || bad "no new-window: $(cat "$WORK/tmux.log")"
grep -qFx "  [ -x; echo hi]" "$WORK/tmux.log" && ok "a brief that starts with - cannot become a flag, and is one argument" || bad "$(tail -5 "$WORK/tmux.log")"
grep -qFx '  [--]' "$WORK/tmux.log" && ok "the command follows --" || bad "no --"
rm -f "$WORK/tmux.up"

printf '\n(18) the blocked-session watch notifies once\n'
printf '{"result":{"agents":[
 {"agent":"claude","agent_status":"blocked","cwd":"%s/alpha","name":"alpha","pane_id":"w1:p1"},
 {"agent":"claude","agent_status":"blocked","cwd":"%s/beta","name":"beta","pane_id":"w1:p2"},
 {"agent":"claude","agent_status":"working","cwd":"%s","name":"loose","pane_id":"w1:p4"}]}}\n' "$W2" "$W2" "$WORK" > "$WORK/herdr.agents"
# alpha has been blocked for 10 minutes by the console's clock; beta only just started to be
printf '{"blocked": {"herdr:w1:p1": {"since": "2026-12-01T11:50:00+00:00", "notified": false}}}\n' > "$S3/console-watch.json"
CC_HOME="$H2" CC_STATE="$S3" CC_CONSOLE_PORT="$PORT4" CC_CONSOLE_WATCH_EVERY=1 CC_SESSIONS_HERDR="$WORK/stub/herdr" \
  CC_SESSIONS_TMUX="$WORK/none" CC_SESSIONS_CCUSAGE="$WORK/none" console serve --watch > "$WORK/server4.log" 2>&1 &
SERVER4_PID=$!
n=0
until [ "$(CC_STATE="$S3" notify tail --json 2> /dev/null | jq '.entries | length' 2> /dev/null)" = "1" ] || [ "$n" -ge 100 ]; do n=$((n + 1)); sleep 0.1; done
sleep 4
CC_STATE="$S3" notify tail --json > "$OUT" 2>&1
is "$(jq '.entries | length' "$OUT")" "1" "one notification, however many checks ran"
is "$(jq -r '.entries[0].urgent' "$OUT")" "true" "it is urgent"
is "$(jq -r '.entries[0].brain' "$OUT")" "alpha" "it names the brain"
is "$(jq -r '.entries[0].from' "$OUT")" "console" "from the console"
jq -r '.entries[0].text' "$OUT" | grep -q "blocked for 10 minutes" && ok "it says how long" || bad "text: $(jq -r '.entries[0].text' "$OUT")"
is "$(jq -r '.blocked["herdr:w1:p1"].notified' "$S3/console-watch.json")" "true" "the episode is marked"
is "$(jq -r '.blocked["herdr:w1:p2"].notified' "$S3/console-watch.json")" "false" "a session blocked for no time is not notified"
is "$(jq -r '.blocked | keys | length' "$S3/console-watch.json")" "2" "the working session is not an episode"
# the episode ends when the session is unblocked; a new block starts a new one
printf '{"result":{"agents":[]}}\n' > "$WORK/herdr.agents"
sleep 3
is "$(jq -r '.blocked | length' "$S3/console-watch.json")" "0" "an unblocked session leaves no episode"
kill "$SERVER4_PID" 2> /dev/null
wait "$SERVER4_PID" 2> /dev/null
SERVER4_PID=""
is "$(grep -c Traceback "$WORK/server4.log")" "0" "the watch logged no traceback"
is "$(grep -c Traceback "$WORK/server3.log")" "0" "the second server logged no traceback"

printf '\n(19) the login job\n'
FH="$WORK/fakehome"
HOME="$FH" run console install --dry-run
check_exit 0 $?
says "org.claude-computer.console"
says "$FH/Library/LaunchAgents/org.claude-computer.console.plist"
says "<string>serve</string>"
says "<string>--watch</string>"
says "RunAtLoad"
[ ! -e "$FH/Library/LaunchAgents/org.claude-computer.console.plist" ] && ok "the dry run wrote nothing" || bad "the dry run wrote a plist"
HOME="$FH" CC_CONSOLE_LAUNCHCTL="$WORK/none" run console install
check_exit 3 $?
says "launchctl"
HOME="$FH" CC_CONSOLE_LAUNCHCTL="$WORK/stub/launchctl" run console install
check_exit 0 $?
PL="$FH/Library/LaunchAgents/org.claude-computer.console.plist"
[ -f "$PL" ] && ok "the plist is under HOME" || bad "no plist at $PL"
python3 -I - "$PL" << 'PY' > "$WORK/plist.txt" 2>&1
import plistlib, sys
d = plistlib.load(open(sys.argv[1], "rb"))
assert d["Label"] == "org.claude-computer.console", d["Label"]
assert d["RunAtLoad"] is True
assert d["ProgramArguments"][-2:] == ["serve", "--watch"], d["ProgramArguments"]
assert "KeepAlive" not in d
assert d["EnvironmentVariables"]["HOME"].endswith("fakehome")
print("ok")
PY
is "$(cat "$WORK/plist.txt")" "ok" "a valid plist: label, run at load, serve --watch"
grep -q "bootstrap gui/" "$WORK/launchctl.log" && ok "launchctl bootstrap was asked for" || bad "launchctl: $(cat "$WORK/launchctl.log")"
HOME="$FH" CC_CONSOLE_LAUNCHCTL="$WORK/stub/launchctl" run console uninstall
check_exit 0 $?
[ ! -e "$PL" ] && ok "uninstall removed the plist" || bad "plist left"
grep -q "bootout gui/" "$WORK/launchctl.log" && ok "launchctl bootout was asked for" || bad "no bootout"
HOME="$FH" CC_CONSOLE_LAUNCHCTL="$WORK/stub/launchctl" run console uninstall
check_exit 0 $?
says "no login job"

printf '\n(20) Sessions as one view\n'
# A third throwaway instance. alpha: a running session, two open questions (one parked), a blocker, a TASKS.md and an
# activity log with a failed agent and one still running. beta: a dashboard updated today and no log. gamma: a log from
# today and no dashboard. delta: an open question and a TASKS.md with a bad line. eps: a dashboard from 2020, so not in
# play. zeta: a dashboard that cannot be read. The instance's own brain has nothing.
H5="$WORK/home5"
S5="$WORK/state5"
W5="$WORK/w5"
PORT5="$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')"
BASE5="http://127.0.0.1:$PORT5"
mkdir -p "$H5" "$S5" "$W5/alpha" "$W5/beta" "$W5/gamma" "$W5/delta" "$W5/eps" "$W5/zeta/.dashboard"
{
  for b in alpha beta gamma delta eps zeta; do printf '[[brain]]\nname = "%s"\npath = "%s/%s"\n\n' "$b" "$W5" "$b"; done
} > "$H5/brains.toml"
h5() { CC_HOME="$H5" CC_STATE="$S5" "$@"; }
printf '## Now\n- [ ] ship it\n- [ ] second thing\n\n## Next\n- [ ] later thing\n\n## Later\n- [ ] one day\n\n## Done\n- [x] old\n' > "$W5/alpha/TASKS.md"
printf '## Now\n- [] bad box\n- [ ] fine\n' > "$W5/delta/TASKS.md"
h5 dashboard --dir "$W5/alpha" init "Alpha task" --goal "ship the site" --task one=First --task two=Second > /dev/null 2>&1
h5 dashboard --dir "$W5/alpha" task one "done" > /dev/null 2>&1
h5 dashboard --dir "$W5/alpha" question q1 "Ship it?" --default "yes" --hold > /dev/null 2>&1
h5 dashboard --dir "$W5/alpha" question q2 "Which colour?" --hold > /dev/null 2>&1
h5 dashboard --dir "$W5/alpha" question q3 "Move the docs?" --hold > /dev/null 2>&1
h5 dashboard --dir "$W5/alpha" blocker b1 "CI is red" > /dev/null 2>&1
h5 dashboard --dir "$W5/beta" init "Beta task" --task a=A > /dev/null 2>&1
h5 dashboard --dir "$W5/delta" init "Delta task" --task a=A > /dev/null 2>&1
h5 dashboard --dir "$W5/delta" question q9 "Delete it?" --hold > /dev/null 2>&1
h5 dashboard --dir "$W5/eps" init "Old" --task a=A > /dev/null 2>&1
edit_json "$W5/alpha/.dashboard/state.json" '.updated = "2026-12-01T11:00:00+00:00" | (.questions[] | select(.id == "q3")) += {resolution: "parked"}'
edit_json "$W5/beta/.dashboard/state.json" '.updated = "2026-12-01T08:00:00+00:00"'
edit_json "$W5/delta/.dashboard/state.json" '.updated = "2026-12-01T06:00:00+00:00"'
edit_json "$W5/eps/.dashboard/state.json" '.updated = "2020-01-01T00:00:00+00:00"'
printf '{ not json' > "$W5/zeta/.dashboard/state.json"
# `dashboard` logged each change on the real clock: only alpha and gamma keep a log, and it is on the console's
rm -rf "$W5/beta/.activity" "$W5/delta/.activity" "$W5/eps/.activity"
cp "$WORK/alpha/.activity/events.jsonl" "$W5/alpha/.activity/events.jsonl"
mkdir -p "$W5/gamma/.activity"
printf '{"ts":"2026-12-01T07:00:00+00:00","kind":"step","actor":"main","text":"hello from gamma"}\n' > "$W5/gamma/.activity/events.jsonl"
printf '{"result":{"agents":[{"agent":"claude","agent_status":"working","cwd":"%s/alpha","name":"alpha","pane_id":"w1:p1"}]}}\n' "$W5" > "$WORK/herdr.agents"
# the server runs ahead of UTC (a time at year 9999 cannot be placed in that zone), the fixtures' day is still the 1st
TZ=Asia/Kolkata CC_HOME="$H5" CC_STATE="$S5" CC_CONSOLE_PORT="$PORT5" CC_SESSIONS_HERDR="$WORK/stub/herdr" CC_SESSIONS_TMUX="$WORK/none" \
  CC_SESSIONS_CCUSAGE="$WORK/none" console serve > "$WORK/server6.log" 2>&1 &
SERVER5_PID=$!
n=0
until curl -s -o /dev/null --max-time 2 "$BASE5/state.json" || [ "$n" -ge 100 ]; do n=$((n + 1)); sleep 0.1; done
get5() { p="$1"; shift; CODE="$(curl -s --path-as-is --max-time 10 -D "$HDR" -o "$OUT" -w '%{http_code}' "$@" "$BASE5$p")"; }
cat > "$WORK/tiles.py" << 'PY'
import re, sys
body = open(sys.argv[1], encoding="utf-8").read()
out = []
for m in re.finditer(r'<(?:a|span) class="tile"([^>]*)><span class="tile-n">(.*?)</span><span class="tile-w">(.*?)</span>(?:<span class="tile-h">(.*?)</span>)?', body):
    attrs, n, word, hint = m.groups()
    tone = re.search(r'data-tone="(\w+)"', attrs)
    out.append(f"{word}={n}:{tone.group(1) if tone else '-'}" + (f" ({hint})" if hint else ""))
print("; ".join(out))
PY
tiles_are() { is "$(python3 -I "$WORK/tiles.py" "$OUT")" "$1" "$2"; }

# ---- the list: groups, rows, tiles
get5 /sessions.json
code_is 200 "/sessions.json"
hsays "application/json"
is "$(jq -r '[.rows[] | "\(.brain):\(.group)"] | join(",")' "$OUT")" \
  "claude-computer:null,alpha:working,beta:quiet,gamma:quiet,delta:waiting,eps:null,zeta:unreadable" "each brain's group; a brain in none is null"
is "$(jq -r '[.waiting, .in_play, .quieter, .agents, .agents_failed_today, .running_known] | join(",")' "$OUT")" "3,4,2,1,1,true" "waiting (parked not counted), in play, quieter, agents, failed, backend known"
is "$(jq -r '.rows[] | select(.brain == "alpha") | [.waiting, .events_today, .agents_running, (.sessions | length)] | join(",")' "$OUT")" "2,6,1,1" "alpha: questions, events today, agents, sessions"
is "$(jq -r '.rows[] | select(.brain == "beta") | .activity' "$OUT")" "missing" "a brain without a log says missing"
get5 /sessions
code_is 200 "/sessions"
tiles_are "waiting=3:amber; in play=4:-; working=1:-; quiet today=2:-; agents=1:red (1 failed today)" "the tiles: numbers, and amber only for waiting, red only for the failed agent"
python3 -I - "$OUT" << 'PY' > "$WORK/order.txt" 2>&1
import re, sys
b = open(sys.argv[1], encoding="utf-8").read()
at = lambda s: b.index(s)
order = [">Working<", ">alpha</a>", ">Waiting on you<", ">delta</a>", ">Quiet today<", ">beta</a>", ">gamma</a>", ">Could not be read<", ">zeta</a>"]
assert [at(x) for x in order] == sorted(at(x) for x in order), "groups in order; a quiet brain with the newest update first"
assert ">eps</a>" not in b, "a brain with nothing today is not listed"
assert ">claude-computer</a>" not in b
assert "2 brains quieter than that" in b, "the count of those not listed"
row = lambda name: re.search(r'<li class="row"><span class="row-main"><a class="dash-link" href="/sessions/' + name + '">.*?</li>', b, re.S).group(0)
a = row("alpha")
for want in ("Alpha task", "1 of 2 tasks done", "2 questions waiting", "6 events today", "1 agent running", "working"):
    assert want in a, want
assert "no dashboard" in row("gamma") and "1 event today" in row("gamma")
assert "Beta task" in row("beta") and "events" not in row("beta"), "a brain with no log shows no event count"
assert "1 question waiting" in row("delta")
print("ok")
PY
is "$(cat "$WORK/order.txt")" "ok" "Working, Waiting on you, Quiet today, Could not be read; each row's dashboard, waiting count and log"
says "Cost not checked: ccusage is not installed"
for f in waiting working quiet agents; do
  get5 "/sessions?show=$f"
  code_is 200 "/sessions?show=$f"
  case "$f" in
    waiting) want="alpha delta" ;;
    working) want="alpha" ;;
    quiet) want="beta gamma" ;;
    agents) want="alpha" ;;
  esac
  got="$(grep -o 'class="dash-link" href="/sessions/[a-z-]*"' "$OUT" | sed 's|.*/sessions/||; s|"||' | tr '\n' ' ' | sed 's/ $//')"
  is "$got" "$want" "?show=$f lists only those brains"
  says 'aria-current="true"'
done
get5 "/sessions?show=nonsense"
says ">Working<"
# a tile is a link to what it counts
get5 /sessions
says 'href="/sessions?show=waiting"'
says 'href="/sessions?show=agents"'

# ---- the badge: the same number as Home's Waiting on you, on every page
get5 /
tiles_are "" "Home has no tiles of its own"
says 'Waiting on you<span class="count">3</span>'
for pg in / /tasks /tasks/alpha /mac /sessions /sessions/alpha /sessions/alpha/board /sessions/alpha/plan /sessions/alpha/live /sessions/beta /nope; do
  get5 "$pg"
  if grep -qF 'aria-label="Sessions, 3 questions waiting"' "$OUT" && grep -qF '>Sessions<span class="badge">3</span>' "$OUT"; then ok "$pg: the Sessions tab says 3 waiting"; else bad "$pg: no badge 3"; fi
done

# ---- one brain: Overview
get5 /sessions/alpha
code_is 200 "/sessions/alpha"
for v in Overview Board Plan Live; do says ">$v</a>"; done
says 'aria-current="page">Overview</a>'
says "‹ Sessions"
tiles_are "waiting=2:amber; open tasks=4:-; events today=6:-; agents running=1:red (1 failed today); blockers=1:red" "Overview tiles"
says 'id="waiting"'
says "Ship it?"
says "Proposed default:"
says 'data-do="question.answer"'
lacks "Move the docs?"
says "1 question parked"
says "CI is red"
says "w1:p1"
python3 -I - "$OUT" << 'PY' > "$WORK/order.txt" 2>&1
b = open(__import__("sys").argv[1], encoding="utf-8").read()
at = lambda s: b.index(s)
assert at("feat: schema") < at("Use &lt;b&gt;D1&lt;/b&gt;") < at("Review the schema") < at("Build the schema"), "the latest events, newest first"
assert "Use <b>D1</b>" not in b, "event text is escaped"
assert b.count("Review the schema") == 1, "an agent's start and end are one entry"
assert "agent-end" not in b and "agent-start" not in b
print("ok")
PY
is "$(cat "$WORK/order.txt")" "ok" "the last events, newest first, escaped, an agent paired"
says "failed in 5 min"
says "two issues"
# a brain without a dashboard or a log says so, and its tiles are dashes, not zeros
get5 /sessions/gamma
tiles_are "waiting=–:- (no dashboard); open tasks=–:- (no TASKS.md); events today=1:-; agents running=0:-; blockers=–:- (no dashboard)" "a brain with no dashboard and no TASKS.md"
says "hello from gamma"
get5 /sessions/beta
tiles_are "waiting=0:-; open tasks=–:- (no TASKS.md); events today=–:- (no log); agents running=–:- (no log); blockers=0:-" "a brain with no activity log: dashes, not zeros"
says "no log"
says "no activity log yet"
get5 /sessions/nobody
code_is 404 "an unknown brain"
get5 /sessions/alpha/extra
code_is 404 "an unknown view"

# ---- Plan
get5 /sessions/alpha/plan
code_is 200 "/sessions/alpha/plan"
says 'aria-current="page">Plan</a>'
tiles_are "now=2:-; next=1:-; later=1:-; done=1:-; problems=0:-" "Plan tiles"
for col in now next later; do says "id=\"$col\""; done
says "ship it"
says "later thing"
says "one day"
lacks ">old<"
says "1 task done"
get5 /sessions/alpha/plan.json
is "$(jq -S . "$OUT" | cksum)" "$(activity plan --json --root "$W5/alpha" | jq -S . | cksum)" "plan.json is what activity plan --json prints"
get5 /sessions/delta/plan
tiles_are "now=1:-; next=0:-; later=0:-; done=0:-; problems=1:red" "a TASKS.md with a bad line: the problem is counted, in red"
says "fine"
says "TASKS.md:2"
says "bad checkbox"
get5 /sessions/beta/plan
code_is 200 "/sessions/beta/plan (no TASKS.md)"
tiles_are "now=–:-; next=–:-; later=–:-; done=–:-; problems=0:-" "no TASKS.md: dashes"
says "no TASKS.md"

# ---- Live
get5 /sessions/alpha/live
code_is 200 "/sessions/alpha/live"
says 'aria-current="page">Live</a>'
tiles_are "events today=6:-; decisions today=1:-; commits today=1:-; agents running=1:-; failed today=1:red" "Live tiles"
python3 -I - "$OUT" << 'PY' > "$WORK/order.txt" 2>&1
b = open(__import__("sys").argv[1], encoding="utf-8").read()
at = lambda s: b.index(s)
want = ["feat: schema", "Use &lt;b&gt;D1&lt;/b&gt;", "Review the schema", "Build the schema", "Schema: 12 tests"]
assert [at(x) for x in want] == sorted(at(x) for x in want), "newest first"
assert b.count("Review the schema") == 1 and b.count("Build the schema") == 1, "start and end paired"
assert 'href="docs/schema.md"' not in b and "docs/schema.md" in b, "a path link is text, never an address"
print("ok")
PY
is "$(cat "$WORK/order.txt")" "ok" "the timeline: newest first, one entry per agent, a path is not linked"
says "failed in 5 min"
says "running"
says "events.json"
get5 "/sessions/alpha/live?kind=decision"
says "Use &lt;b&gt;D1"
lacks "feat: schema"
get5 "/sessions/alpha/live?kind=agent"
says "Build the schema"
lacks "feat: schema"
get5 "/sessions/alpha/live?kind=failed"
says "Review the schema"
lacks "Build the schema"
get5 /sessions/alpha/events.json
code_is 200 "events.json"
hsays "application/json"
is "$(jq -r '[.total, (.items | length), .agents_running, .agents_failed_today] | join(",")' "$OUT")" "6,5,1,1" "events.json: six events, five entries (a start and end are one)"
is "$(jq -r '.items[0].text' "$OUT")" "feat: schema" "events.json: newest first"
is "$(jq -r '[.items[] | select(.type == "agent") | "\(.actor)=\(.state)"] | sort | join(",")' "$OUT")" "a1=running,a2=fail" "events.json: each agent's state"
get5 /sessions/beta/live
code_is 200 "/sessions/beta/live (no log)"
tiles_are "events today=–:- (no log); decisions today=–:-; commits today=–:-; agents running=–:-; failed today=–:-" "no log: dashes, not zeros"
says "no activity log yet"
get5 /sessions/beta/events.json
is "$(jq -r '[.status, (.items | length), .total] | join(",")' "$OUT")" "missing,0,0" "events.json of a brain with no log"
# a half-written last line is counted and named; the good lines still show
printf 'not json\n' >> "$W5/gamma/.activity/events.jsonl"
get5 /sessions/gamma/live
code_is 200 "/sessions/gamma/live with a bad line"
says "hello from gamma"
says "broken"
says "skipped"
get5 /sessions/gamma
says "hello from gamma"
# a log that is not simply ok is not a count: its tiles are dashes (never 0), and the usable lines still list
get5 /sessions/gamma/live
tiles_are "events today=–:- (log broken); decisions today=–:-; commits today=–:-; agents running=–:-; failed today=–:-" "a log with a bad line: dashes, not zeros"
get5 /sessions/gamma
tiles_are "waiting=–:- (no dashboard); open tasks=–:- (no TASKS.md); events today=–:- (log broken); agents running=–:- (log broken); blockers=–:- (no dashboard)" "Overview of a brain whose log is broken"
get5 /sessions.json
is "$(jq -r '.rows[] | select(.brain == "gamma") | [.activity, .events_today, .agents_running] | map(tostring) | join(",")' "$OUT")" "broken,null,null" "sessions.json: a broken log has no counts"
is "$(jq -r '.logs_unreadable' "$OUT")" "1" "sessions.json: one log could not be read"
get5 /sessions
tiles_are "waiting=3:amber; in play=4:-; working=1:-; quiet today=2:-; agents=1:red (1 failed today; 1 log not read)" "the Sessions agents tile does not count an unreadable log as zero, and says so"
# no usable line at all: a log the console may not read
if [ "$(id -u)" != 0 ]; then
  mkdir -p "$W5/zeta/.activity"
  printf '{"ts":"2026-12-01T07:00:00+00:00","kind":"step","text":"x"}\n' > "$W5/zeta/.activity/events.jsonl"
  chmod 000 "$W5/zeta/.activity/events.jsonl"
  get5 /sessions/zeta/live
  code_is 200 "/sessions/zeta/live with an unreadable log"
  tiles_are "events today=–:- (log broken); decisions today=–:-; commits today=–:-; agents running=–:-; failed today=–:-" "an unreadable log: dashes"
  says "cannot read"
  chmod 600 "$W5/zeta/.activity/events.jsonl"
  rm -rf "$W5/zeta/.activity"
fi
# one event with a time no calendar can place must not take the pages down
mkdir -p "$W5/eps/.activity"
printf '{"ts":"0001-01-01T00:00:00Z","kind":"step","actor":"main","text":"far past"}\n{"ts":"9999-12-31T23:59:59Z","kind":"step","actor":"main","text":"far future"}\n{"ts":"2026-12-01T10:00:00+00:00","kind":"step","actor":"main","text":"an ordinary one"}\n' > "$W5/eps/.activity/events.jsonl"
for pg in /sessions /sessions.json /sessions/eps /sessions/eps/live /sessions/eps/events.json /sessions/alpha /; do
  get5 "$pg"
  code_is 200 "$pg with an event at year 1 and one at year 9999 in a log"
done
get5 /sessions/eps/live
tiles_are "events today=1:-; decisions today=0:-; commits today=0:-; agents running=0:-; failed today=0:-" "only the placeable event is today"
python3 -I - "$OUT" << 'PY' > "$WORK/order.txt" 2>&1
b = open(__import__("sys").argv[1], encoding="utf-8").read()
at = lambda s: b.index(s)
assert at("far future") < at("an ordinary one") < at("far past"), "newest first, by the real time"
print("ok")
PY
is "$(cat "$WORK/order.txt")" "ok" "an extreme time sorts by its value, not into a crash"
rm -rf "$W5/eps/.activity"

# ---- the pages need no script to read
get5 /sessions/alpha
python3 -I - "$OUT" << 'PY' > "$WORK/hash.txt" 2>&1
import re, sys
b = open(sys.argv[1], encoding="utf-8").read()
btn = re.findall(r"<button[^>]*>", b)
assert btn and all('type="button"' in x for x in btn), "buttons only"
assert "<form" not in b
assert b.count('class="tile"') >= 5 and "Latest events" in b and "Waiting on you" in b
assert len(re.findall(r"<script(?:\s[^>]*)?>", b)) == 1
print("ok")
PY
is "$(cat "$WORK/hash.txt")" "ok" "the brain's page reads with no script: tiles, questions and events are text"

# ---- no backend: Working is not checked, never zero
rm -f "$WORK/herdr.agents"
get5 /sessions.json
is "$(jq -r '[.running_known, .rows[1].group] | join(",")' "$OUT")" "false,waiting" "no backend: alpha is listed as waiting, and the backend is not known"
get5 /sessions
tiles_are "waiting=3:amber; in play=4:-; working=–:- (no backend); quiet today=2:-; agents=1:red (1 failed today; 1 log not read)" "no backend: working is a dash"
says "No session backend"
lacks "No Claude session is running"
get5 /sessions/alpha
says "No session backend"

# ---- nothing waiting: no amber anywhere, no badge; and a clean brain has no red
edit_json "$W5/alpha/.dashboard/state.json" '.questions = [] | .blockers = []'
edit_json "$W5/delta/.dashboard/state.json" '.questions = []'
get5 /sessions
tiles_are "waiting=0:-; in play=4:-; working=–:- (no backend); quiet today=4:-; agents=1:red (1 failed today; 1 log not read)" "nothing waiting: the waiting tile is plain"
lacks 'data-tone="amber">'
lacks 'class="badge"'
get5 /sessions/alpha
tiles_are "waiting=0:-; open tasks=4:-; events today=6:-; agents running=1:red (1 failed today); blockers=0:-" "no questions, no blockers: plain tiles"
lacks 'data-tone="amber">'
get5 /
says "No open questions in the dashboards that could be read."
says "zeta: its questions were not read"
lacks 'class="badge"'
# the board's own tiles
get5 /sessions/alpha/board
tiles_are "done=1:-; in progress=0:-; to do=1:-; waiting=0:-; blockers=0:-" "Board tiles"
get5 /sessions/beta/board
tiles_are "done=0:-; in progress=0:-; to do=1:-; waiting=0:-; blockers=0:-" "Board tiles of another brain"
is "$(grep -c Traceback "$WORK/server6.log")" "0" "the server logged no traceback"
kill "$SERVER5_PID" 2> /dev/null
wait "$SERVER5_PID" 2> /dev/null
SERVER5_PID=""
rm -f "$WORK/herdr.agents"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
