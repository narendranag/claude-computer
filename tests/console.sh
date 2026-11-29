#!/usr/bin/env bash
# tests/console.sh — bin/console: the local server and its read-only pages (docs/CONSOLE.md).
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
# (8) the map-check summary the console reads · (9) `open` with the stub opener, `stop` · (10) a port that is
# not the console's.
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
export CC_STATE CC_CONSOLE_NOW CC_NOTIFY_BANNER
unset XDG_STATE_HOME CC_NOTIFY_FROM CC_CONSOLE_PORT CC_CONSOLE_OPENER
PATH="$ROOT/bin:$PATH"
OUT="$WORK/out.txt"
HDR="$WORK/headers.txt"
OTHER_PID=""
SERVER_PID=""
cleanup() {
  console stop > /dev/null 2>&1
  [ -n "$SERVER_PID" ] && kill "$SERVER_PID" 2> /dev/null
  [ -n "$OTHER_PID" ] && kill "$OTHER_PID" 2> /dev/null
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
says "arrive in the next release"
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
for page in Home Dashboards Tasks "This Mac"; do says ">$page</a>"; done
get /dashboards
code_is 200 "/dashboards"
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
get /dashboards/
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
assert "<script" not in body.lower(), "the page has a script"
assert " style=" not in body, "the page has an inline style attribute"
assert re.search(r"(?i)\b(src|href)=[\"']?https?://[^\"']*\.(js|css|png|gif|svg)", body) is None, "a page loads an outside file"
print("ok")
PY
is "$(cat "$WORK/hash.txt")" "ok" "the inline style is allowed by its hash; no script, no style attribute, no outside file"

printf '\n(4) no path traversal\n'
for p in /tasks/../x /tasks/..%2Fx /tasks/%2e%2e%2f%2e%2e%2fetc%2fpasswd /tasks/..%2F..%2F..%2Fetc%2Fpasswd /tasks/%2Fetc%2Fpasswd \
  /dashboards/../../etc/passwd /dashboards/..%2F..%2Fetc%2Fpasswd /dashboards/%2Fetc%2Fpasswd /dashboards/unknown /tasks/unknown \
  /../../../etc/passwd /%2e%2e/%2e%2e/etc/passwd //evil.example/x /tasks/alpha/extra /dashboards/alpha/../beta /tasks/alpha%00 /tasks/%00; do
  get "$p"
  case "$CODE" in 404 | 400) ok "$p -> $CODE" ;; *) bad "$p -> $CODE" ;; esac
  grep -q 'root:' "$OUT" && bad "$p leaked a file"
done
get /tasks/beta
code_is 200 "a registered brain by its exact name"
get /tasks/ALPHA
code_is 404 "names are exact"

printf '\n(5) a dashboard page, as it is\n'
get /dashboards/alpha
code_is 200 "/dashboards/alpha"
cmp -s "$OUT" "$WORK/alpha/.dashboard/index.html" && ok "the body is the file, byte for byte" || bad "the dashboard page was changed"
hsays "script-src 'sha256-"
hlacks "unsafe-inline"
hsays "frame-ancestors 'none'"
hlacks "access-control"
python3 -I - "$OUT" "$HDR" << 'PY' > "$WORK/hash.txt" 2>&1
import base64, hashlib, re, sys
body = open(sys.argv[1], encoding="utf-8").read()
hdr = open(sys.argv[2], encoding="utf-8").read()
for tag in ("script", "style"):
    for block in re.findall(rf"<{tag}>(.*?)</{tag}>", body, re.S):
        h = "'sha256-" + base64.b64encode(hashlib.sha256(block.encode()).digest()).decode() + "'"
        assert h in hdr, f"the header does not allow the page's {tag}"
print("ok")
PY
is "$(cat "$WORK/hash.txt")" "ok" "the header allows the page's own script and style by hash"
get /dashboards/beta
code_is 404 "a brain with no dashboard page"
get /dashboards/claude-computer
code_is 404 "the instance with no dashboard page"
# a dashboard page that is a link out of the brain's folder is not served
mkdir -p "$WORK/beta/.dashboard"
printf 'outside the folder\n' > "$WORK/outside.html"
ln -s "$WORK/outside.html" "$WORK/beta/.dashboard/index.html"
get /dashboards/beta
code_is 404 "a symlink out of the folder is not followed"
rm -f "$WORK/beta/.dashboard/index.html"

printf '\n(6) blocks that are not ok show their status\n'
# groups: waiting -> live -> earlier
edit_json "$AS" '.questions |= map(select(.id != "q-hold" and .id != "q-prop"))'
get /dashboards
says "Live: updated in the last 36 h"
lacks "Waiting on you"
edit_json "$AS" '.updated = "2026-11-20T10:00:00+00:00"'
get /dashboards
says ">Earlier<"
get /
says "Nothing is waiting on you."
# a dashboard that cannot be read
printf '{ not json' > "$WORK/beta/.dashboard/state.json"
get /
code_is 200 "/ with a broken dashboard"
says "its questions were not read"
says "broken"
get /dashboards
code_is 200 "/dashboards with a broken dashboard"
says "Could not be read"
says "No dashboard"
printf '{"version": 2, "title": "x"}\n' > "$WORK/beta/.dashboard/state.json"
get /dashboards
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

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
