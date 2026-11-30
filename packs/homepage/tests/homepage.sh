#!/usr/bin/env bash
# packs/homepage/tests/homepage.sh — the homepage pack: a richer Home and the /live page in bin/console, offline.
#
# Usage: ./packs/homepage/tests/homepage.sh
#
# One throwaway instance (CC_HOME, CC_STATE, a fake HOME with a fake ~/.claude and fake browsers) and one
# console server on a random port. packs.toml and instance.toml are read at each request, so the cases switch the
# pack, its flag and its neighbours (google, fleet) by rewriting them between requests. Stand-ins on the PATH or
# named by CC_SESSIONS_* and CC_HOMEPAGE_* answer for herdr, tmux, ccusage, gcal and tailscale from files, so no
# case runs a real one, reaches a network or opens a browser.
#
# Cases: (1) the pack is off: every page as before, no /live, the same CSP hashes, no pack text · (2) on: the
# time and the zones (offset, day or night, working hours), a bad zone named · (3) the brains grid: monogram, last
# commit, Now and overdue, the console's own buttons · (4) search markers · (5) the calendar: only with google,
# its failure shown, never an empty pass, text escaped · (6) devices: only with fleet, tailscale missing is "not
# checked" · (7) browser history: off by default, then Chrome's bookmarks and most-visited, Safari "not readable",
# the temp copy gone · (8) /live: spaces, cards, subagents from meta.json, message arcs from to and summary,
# no body anywhere · (9) usage from ccusage, "usage unavailable" without it · (10) tmux and no backend · (11) the
# safety model is unchanged: 421, /act, CSP hashes, no outside source · (12) `console open live` · (13) the
# pack's stylesheet uses variables only.
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
# SC2015: `ok` and `bad` never fail, so A && ok || bad is if-then-else here.
# SC2016: the stubs are written single-quoted on purpose; they expand when they run.
# shellcheck disable=SC2015,SC2016
set -uo pipefail

cd -P "$(dirname "$0")/../../.." || exit 1
ROOT="$PWD"
for t in uv curl jq python3 git; do command -v "$t" > /dev/null || { echo "$t is required" >&2; exit 1; }; done

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-homepage-test.XXXXXX")" && pwd -P)"
. tests/home.sh
SERVER_PID=""
trap '[ -n "$SERVER_PID" ] && kill "$SERVER_PID" 2> /dev/null; rm -rf "$WORK" "$CC_HOME"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
is()  { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
says() { if grep -qF -- "$1" "$OUT"; then ok "says: $1"; else bad "no '$1' in: $(head -c 300 "$OUT" | tr '\n' ' ')"; fi; }
lacks() { if grep -qF -- "$1" "$OUT"; then bad "has '$1'"; else ok "no: $1"; fi; }
hsays() { if grep -qiF -- "$1" "$HDR"; then ok "header: $1"; else bad "no header '$1' in: $(head -c 400 "$HDR")"; fi; }
hlacks() { if grep -qiF -- "$1" "$HDR"; then bad "header has '$1'"; else ok "no header: $1"; fi; }
banner() { printf '\n%s\n' "== $1"; }

export TZ=UTC
export HOME="$WORK/home"
export CC_STATE="$WORK/state"
export CC_CONSOLE_NOW="2026-12-01T12:00:00+00:00" # a Tuesday
export CC_NOTIFY_BANNER=off
export CC_HOMEPAGE_TTL=0
export TMPDIR="$WORK/tmp"
unset XDG_STATE_HOME CC_CONSOLE_PORT CC_CONSOLE_OPENER CC_CONSOLE_EDITOR CC_CONSOLE_WATCH_EVERY
export CC_SESSIONS_HERDR="$WORK/stub/herdr" CC_SESSIONS_TMUX="$WORK/stub/tmux" CC_SESSIONS_CCUSAGE="$WORK/stub/ccusage" CC_SESSIONS_CLAUDE="$WORK/none"
export CC_HOMEPAGE_GCAL="$WORK/stub/gcal" CC_HOMEPAGE_TAILSCALE="$WORK/stub/tailscale" CC_HOMEPAGE_CHROME_DIR="$WORK/chrome" CC_HOMEPAGE_SAFARI_DIR="$WORK/safari"
export CC_CONSOLE_LAUNCHCTL="$WORK/none"
PATH="$ROOT/bin:$PATH"
OUT="$WORK/out.txt"
HDR="$WORK/headers.txt"
PORT="$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')"
BASE="http://127.0.0.1:$PORT"
export CC_CONSOLE_PORT="$PORT"
mkdir -p "$HOME" "$TMPDIR" "$CC_STATE" "$WORK/stub" "$CC_HOME/machines"

get() { p="$1"; shift; CODE="$(curl -s --path-as-is --max-time 20 -D "$HDR" -o "$OUT" -w '%{http_code}' "$@" "$BASE$p")"; }
code_is() { if [ "$CODE" = "$1" ]; then ok "$2 -> $1"; else bad "$2: want $1, got $CODE ($(head -c 200 "$OUT"))"; fi; }
packs() { printf 'enabled = [%s]\n' "$1" > "$CC_HOME/packs.toml"; }
inst() { printf '[instance]\nschema = 1\n\n[[console.link]]\nname = "Docs"\nurl = "https://example.com/docs"\n\n[homepage]\n%s\n' "$1" > "$CC_HOME/instance.toml"; }
ZONES='zones = [{ label = "Kolkata", tz = "Asia/Kolkata" }, { label = "Los Angeles", tz = "America/Los_Angeles" }, { label = "London", tz = "Europe/London" }, { label = "Nowhere", tz = "Nowhere/Land" }]'

# ---------------------------------------------------------------- fixtures
ALPHA="$WORK/alpha"
BETA="$WORK/beta"
mkdir -p "$ALPHA" "$BETA"
printf '# alpha\n' > "$ALPHA/CLAUDE.md"
printf '## Now\n- [ ] overdue thing 📅 2026-11-01\n- [ ] later thing 📅 2026-12-05\n- [ ] plain one\n- [ ] fourth one\n\n## Done\n' > "$ALPHA/TASKS.md"
git -C "$ALPHA" init -q 2> /dev/null
git -C "$ALPHA" add -A
GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com GIT_COMMITTER_DATE="2026-12-01T09:00:00+00:00" \
  git -C "$ALPHA" commit -q -m "feat: the first commit subject" 2> /dev/null
printf '## Now\n- [ ] one\n' > "$BETA/TASKS.md"
printf '[[brain]]\nname = "alpha-site"\npath = "%s"\nnote = "the site"\n\n[[brain]]\nname = "beta"\npath = "%s"\n' "$ALPHA" "$BETA" > "$CC_HOME/brains.toml"
dashboard --dir "$ALPHA" init "Alpha dashboard title" --goal "ship it" --task one=First --task two=Second > /dev/null 2>&1
dashboard --dir "$ALPHA" task one "done" > /dev/null 2>&1

# herdr: two workspaces; alpha-s works in core, beta-s is blocked in work, a third session is in no brain
cat > "$WORK/stub/herdr" <<EOF
#!/bin/sh
case "\$1 \$2" in
  "agent list") [ -f "$WORK/herdr.agents" ] && cat "$WORK/herdr.agents" || exit 1 ;;
  "workspace list") [ -f "$WORK/herdr.spaces" ] && cat "$WORK/herdr.spaces" || exit 1 ;;
  *) exit 1 ;;
esac
EOF
printf '{"result":{"agents":[
 {"agent":"claude","agent_status":"working","cwd":"%s","name":"alpha-s","pane_id":"w1:p1","workspace_id":"w1"},
 {"agent":"claude","agent_status":"blocked","cwd":"%s","name":"beta-s","pane_id":"w2:p2","workspace_id":"w2"},
 {"agent":"claude","agent_status":"idle","cwd":"%s","name":"loose-s","pane_id":"w1:p3","workspace_id":"w9"}]}}\n' "$ALPHA" "$BETA" "$WORK/elsewhere" > "$WORK/herdr.agents"
mkdir -p "$WORK/elsewhere"
printf '{"result":{"type":"workspace_list","workspaces":[{"workspace_id":"w1","label":"core"},{"workspace_id":"w2","label":"work"}]}}\n' > "$WORK/herdr.spaces"

# tmux: one claude pane
cat > "$WORK/stub/tmux" <<EOF
#!/bin/sh
case "\$1" in
  list-sessions) [ -f "$WORK/tmux.up" ] ;;
  list-panes) cat "$WORK/tmux.panes" ;;
  *) exit 1 ;;
esac
EOF
printf '%%1\t%s\tclaude\t@1\twin-a\n' "$ALPHA" > "$WORK/tmux.panes"

# ccusage
cat > "$WORK/stub/ccusage" <<EOF
#!/bin/sh
case "\$1" in
  daily) [ -f "$WORK/ccusage.daily" ] && cat "$WORK/ccusage.daily" || exit 1 ;;
  blocks) [ -f "$WORK/ccusage.blocks" ] && cat "$WORK/ccusage.blocks" || exit 1 ;;
  *) exit 1 ;;
esac
EOF
printf '{"daily":[{"period":"2026-11-30","totalCost":1.5,"totalTokens":10},{"period":"2026-12-01","totalCost":12.5,"totalTokens":2500000}]}\n' > "$WORK/ccusage.daily"
printf '{"blocks":[{"isActive":true,"startTime":"2026-12-01T10:00:00.000Z","endTime":"2026-12-01T15:00:00.000Z","costUSD":4.25,"totalTokens":900000,"burnRate":{"costPerHour":2.1},"projection":{"remainingMinutes":180,"totalCost":10.5}}]}\n' > "$WORK/ccusage.blocks"

# gcal and tailscale
cat > "$WORK/stub/gcal" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$WORK/gcal.log"
[ -f "$WORK/gcal.fail" ] && { cat "$WORK/gcal.fail" >&2; exit "\$(cat "$WORK/gcal.exit" 2> /dev/null || echo 1)"; }
cat "$WORK/gcal.json"
EOF
printf '[{"summary":"Standup <b>team</b>","start":{"dateTime":"2026-12-01T14:00:00+00:00"},"end":{"dateTime":"2026-12-01T14:30:00+00:00"},"location":"Room 4","_calendar":"Work"},{"summary":"Holiday","start":{"date":"2026-12-01"},"end":{"date":"2026-12-02"},"_calendar":"Home"}]\n' > "$WORK/gcal.json"
cat > "$WORK/stub/tailscale" <<EOF
#!/bin/sh
[ -f "$WORK/tailscale.json" ] && cat "$WORK/tailscale.json" || exit 1
EOF
printf '{"BackendState":"Running","Self":{"HostName":"this-mac","OS":"macOS","Online":true},"Peer":{"a":{"HostName":"box-direct","OS":"linux","Online":true,"CurAddr":"1.2.3.4:41641","Active":true},"b":{"HostName":"box-relay","OS":"linux","Online":true,"CurAddr":"","Relay":"fra","Active":true},"c":{"HostName":"box-off","OS":"iOS","Online":false,"LastSeen":"2026-11-30T08:00:00Z"}}}\n' > "$WORK/tailscale.json"
chmod +x "$WORK/stub/herdr" "$WORK/stub/tmux" "$WORK/stub/ccusage" "$WORK/stub/gcal" "$WORK/stub/tailscale"

# Claude's own files, in a fake ~/.claude: two live sessions, a transcript with a message body that must never show
BODY="SECRET-BODY-XYZ-do-not-show"
USERTEXT="USER-TEXT-SENTINEL-do-not-show"
SID="aaaaaaaa-1111-2222-3333-444444444444"
mkdir -p "$HOME/.claude/sessions"
printf '{"pid":111,"sessionId":"%s","cwd":"%s","updatedAt":1796000000000}\n' "$SID" "$ALPHA" > "$HOME/.claude/sessions/111.json"
printf '{"pid":222,"sessionId":"bbbbbbbb-1111-2222-3333-444444444444","cwd":"%s","updatedAt":1796000000000}\n' "$BETA" > "$HOME/.claude/sessions/222.json"
printf 'KEY-SENTINEL' > "$HOME/.claude/sessions/111.0123456789abcdef.key"
chmod 000 "$HOME/.claude/sessions/111.0123456789abcdef.key"
SLUG="$(printf '%s' "$ALPHA" | sed 's/[^A-Za-z0-9]/-/g')"
PDIR="$HOME/.claude/projects/$SLUG"
mkdir -p "$PDIR/$SID/subagents"
{
  printf '{"type":"user","timestamp":"2026-12-01T10:00:00Z","message":{"role":"user","content":"%s"}}\n' "$USERTEXT"
  printf '{"type":"assistant","timestamp":"2026-12-01T11:00:00Z","message":{"content":[{"type":"tool_use","name":"SendMessage","input":{"to":"beta-s","summary":"ping about the release","message":"%s"}}]}}\n' "$BODY"
  printf '{"type":"assistant","timestamp":"2026-12-01T11:05:00Z","message":{"content":[{"type":"tool_use","name":"SendMessage","input":{"to":"a1b2c3d4e5f60718","summary":"to my own subagent","message":"%s"}}]}}\n' "$BODY"
  printf '{"type":"assistant","timestamp":"2026-12-01T11:10:00Z","message":{"content":[{"type":"tool_use","name":"SendMessage","input":{"to":"ghost","summary":"to nobody running","message":"%s"}}]}}\n' "$BODY"
  printf '{"type":"assistant","timestamp":"2026-11-20T11:10:00Z","message":{"content":[{"type":"tool_use","name":"SendMessage","input":{"to":"beta-s","summary":"too old to show","message":"%s"}}]}}\n' "$BODY"
} > "$PDIR/$SID.jsonl"
S="$PDIR/$SID/subagents"
printf '{"agentType":"general-purpose","description":"scan the repo","model":"sonnet","finished":false}\n' > "$S/agent-run1.meta.json"
printf '{"type":"user","message":{"content":"%s"}}\n' "$BODY" > "$S/agent-run1.jsonl"
printf '{"agentType":"Explore","description":"read the docs","model":"haiku","finished":true}\n' > "$S/agent-fin1.meta.json"
printf '{"type":"user","message":{"content":"%s"}}\n' "$BODY" > "$S/agent-fin1.jsonl"
printf '{"agentType":"Explore","description":"yesterday only","model":"haiku","finished":true}\n' > "$S/agent-old1.meta.json"
printf '{}\n' > "$S/agent-old1.jsonl"
python3 - "$S" << 'PY'
import os, sys, datetime as dt
d = sys.argv[1]
t = dt.datetime(2026, 12, 1, 12, 0, tzinfo=dt.timezone.utc).timestamp()
for name, age in (("run1", 30), ("fin1", 3 * 3600), ("old1", 30 * 3600)):
    os.utime(f"{d}/agent-{name}.jsonl", (t - age, t - age))
PY

# browsers: Chrome with a Bookmarks file and a History database; Safari behind a permission
mkdir -p "$WORK/chrome/Default" "$WORK/safari"
printf '{"roots":{"bookmark_bar":{"type":"folder","name":"Bar","children":[{"type":"url","name":"Marked <i>page</i>","url":"https://marked.example.net/a"},{"type":"url","name":"Script","url":"javascript:alert(1)"}]},"other":{"type":"folder","name":"Other","children":[]}}}\n' > "$WORK/chrome/Default/Bookmarks"
python3 - "$WORK/chrome/Default/History" << 'PY'
import sqlite3, sys
c = sqlite3.connect(sys.argv[1])
c.execute("CREATE TABLE urls (id INTEGER PRIMARY KEY, url TEXT, title TEXT, visit_count INTEGER)")
c.executemany("INSERT INTO urls (url, title, visit_count) VALUES (?, ?, ?)",
              [("https://www.visited.example.org/one", "x", 40), ("https://visited.example.org/two", "y", 2), ("https://other.example.com/", "z", 7),
               ("file:///etc/passwd", "no", 99), ("javascript:1", "no", 98)])
c.commit()
c.close()
PY
printf 'not a real plist' > "$WORK/safari/Bookmarks.plist"
CAN_BLOCK=0
if [ "$(id -u)" != 0 ]; then chmod 000 "$WORK/safari/Bookmarks.plist"; [ ! -r "$WORK/safari/Bookmarks.plist" ] && CAN_BLOCK=1; fi

# the folder and editor buttons run the opener: a stand-in that only logs, so no case opens a window
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/opener.log"\n' "$WORK" > "$WORK/stub/opener"
chmod +x "$WORK/stub/opener"
export CC_CONSOLE_OPENER="$WORK/stub/opener"

# ---------------------------------------------------------------- the server
inst "$ZONES"
packs ""
console serve > "$WORK/server.log" 2>&1 &
SERVER_PID=$!
n=0
until curl -s -o /dev/null --max-time 2 "$BASE/state.json" || [ "$n" -ge 100 ]; do n=$((n + 1)); sleep 0.1; done
kill -0 "$SERVER_PID" 2> /dev/null && ok "the server is up" || bad "the server did not start: $(head -c 300 "$WORK/server.log")"

# the CSP hash of the page's one style and one script, checked against the page itself
hashes_match() {
  python3 -I - "$OUT" "$HDR" << 'PY'
import base64, hashlib, re, sys
page = open(sys.argv[1], encoding="utf-8").read()
hdr = open(sys.argv[2], encoding="utf-8", errors="replace").read()
csp = re.search(r"(?im)^content-security-policy:\s*(.*)$", hdr).group(1)
def h(t): return "'sha256-" + base64.b64encode(hashlib.sha256(t.encode()).digest()).decode() + "'"
styles = re.findall(r"<style>(.*?)</style>", page, re.S)
scripts = re.findall(r"<script>(.*?)</script>", page, re.S)
ok = len(styles) == 1 and len(scripts) == 1 and h(styles[0]) in csp and h(scripts[0]) in csp
print("yes" if ok else "no")
PY
}

banner "(1) the pack is off: every page as before"
for pg in / /dashboards /tasks /tasks/alpha-site /mac /sessions; do
  get "$pg"
  code_is 200 "$pg"
  if grep -q 'hp-\|data-hp\|/live\|Live</a>' "$OUT"; then bad "$pg has homepage-pack markup"; else ok "$pg has no homepage-pack markup"; fi
done
get /
is "$(grep -o '<nav[^>]*>.*</nav>' "$OUT" | sed 's/<[^>]*>/ /g' | tr -s ' ')" " claude-computer Home Dashboards Tasks Sessions This Mac " "the nav is the five pages"
is "$(hashes_match)" "yes" "the page's style and script are allowed by their hashes"
is "$(grep -c 'Brains' "$OUT")" "0" "Home still has the Now card, not the brains grid"
says "Waiting on you"
says ">Now<"
get /live
code_is 404 "/live with the pack off"
get /live.json
code_is 404 "/live.json with the pack off"
get /state.json
is "$(jq -r 'keys | join(",")' "$OUT")" "brains,generated,links,mac,notify,registry,version" "/state.json keys as before"
# the same with the pack named in packs.toml but gone from the release: Home says so, other pages still draw
packs '"google", "fleet"'
get /
code_is 200 "/ with other packs on and not this one"
lacks "data-hp"
is "$(hashes_match)" "yes" "…the hashes still match"

banner "(2) the pack is on: time and zones"
packs '"homepage"'
get /
code_is 200 "/ with the pack on"
says 'data-hp-clock'
says 'data-hp-tz="Asia/Kolkata"'
says '17:30'
says 'UTC+5:30'
says 'UTC-8'
says '04:00'
says '>night<'
says '>day<'
says 'working hours</span>'
says 'outside working hours'
says 'data-on="true"'
says 'Kolkata'
says 'London'
says 'no time zone named'
says 'Nowhere/Land'
says '12:00'
says 'Source: this Mac'
says 'the browser'
says '>Live</a>'
is "$(hashes_match)" "yes" "the style and script (pack's included) are allowed by their hashes"
inst ''
get /
says 'No other time zones'
inst 'work_hours = [9, 99]'
get /
says 'work_hours: two whole hours'
inst "$ZONES"

banner "(3) the brains grid"
get /
says 'class="hp-brain"'
says 'hp-mono'
says '>AS<'
says '>BE<'
says 'the first commit subject'
says 'Last commit'
says 'not a git repository'
says '1 overdue'
says '4 tasks in Now'
says 'and 1 more'
says 'Alpha dashboard title'
says '1 of 2 tasks done'
says 'data-do="open.folder"'
says 'data-do="open.editor"'
says 'data-do="session.open"'
says '>Claude</button>'
says 'Source: brains.toml'
get /state.json
is "$(jq -r '.brains | length' "$OUT")" "3" "state.json still lists the instance and two brains"

banner "(4) search"
get /
says 'data-hp-search'
says 'data-needs-js hidden'
says 'data-hp-text="alpha-site'
says 'Search brains, links and dashboards'
n_items="$(grep -o 'data-hp-item' "$OUT" | wc -l | tr -d ' ')"
[ "$n_items" -ge 3 ] && ok "brains and links are searchable ($n_items items)" || bad "only $n_items searchable items"

banner "(5) the calendar: only with google"
: > "$WORK/gcal.log"
get /
lacks 'Calendar'
is "$(wc -c < "$WORK/gcal.log" | tr -d ' ')" "0" "gcal was not run with the google pack off"
packs '"homepage", "google"'
get /
says '>Calendar<'
says 'Standup &lt;b&gt;team&lt;/b&gt;'
lacks 'Standup <b>'
says '14:00'
says 'all day'
says 'Room 4'
says 'Source: gcal today --json'
grep -qx 'today --json' "$WORK/gcal.log" && ok "gcal today --json was the call" || bad "gcal log: $(cat "$WORK/gcal.log")"
printf 'boom: the api said no\n' > "$WORK/gcal.fail"
printf '1' > "$WORK/gcal.exit"
get /
says 'gcal today stopped with exit 1'
says 'the api said no'
lacks 'No events today'
printf 'credentials not set\n' > "$WORK/gcal.fail"
printf '5' > "$WORK/gcal.exit"
get /
says 'not checked'
says 'gcal is not set up'
lacks 'No events today'
rm -f "$WORK/gcal.fail"
printf '[]\n' > "$WORK/gcal.json"
get /
says 'No events today'
printf 'not json' > "$WORK/gcal.json"
get /
says 'answered in a way this page does not know'

banner "(6) devices: only with fleet"
get /
lacks '>Devices<'
packs '"homepage", "fleet"'
get /
says '>Devices<'
says 'box-direct'
says 'direct'
says 'relay fra'
says 'box-off'
says 'offline'
says 'this Mac'
says 'Source: tailscale status --json'
rm -f "$WORK/tailscale.json"
get /
says 'Devices'
says 'not checked'
says 'tailscale did not answer'
printf '{"BackendState":"Stopped"}\n' > "$WORK/tailscale.json"
get /
says 'tailscale is Stopped'

banner "(7) browser history: off by default"
packs '"homepage"'
get /
lacks 'visited.example.org'
lacks 'Marked'
lacks 'most-visited'
inst "$ZONES
browser_history = true"
get /
says 'Chrome: bookmarks and most-visited sites'
says 'visited.example.org'
says '42 visits'
says 'other.example.com'
lacks 'etc/passwd'
lacks 'passwd'
says 'Marked &lt;i&gt;page&lt;/i&gt;'
lacks 'javascript:alert'
says 'sent nowhere'
if [ "$CAN_BLOCK" = 1 ]; then
  says 'Safari'
  says 'not readable'
  says 'Full Disk Access'
else
  ok "(running as a user that can read a mode-000 file: the Safari case is not checked here)"
fi
find "$TMPDIR" -mindepth 1 > "$WORK/tmp.list"
is "$(grep -cF "$TMPDIR/cc-homepage-" "$WORK/tmp.list")" "0" "the temp copy of History is gone"
hlacks "http://"
rm -rf "$WORK/chrome"
get /
says 'Chrome'
says 'folder was not found'
inst "$ZONES"

banner "(8) /live"
get /live
code_is 200 "/live"
says '<svg class="hp-map"'
says 'aria-current="page">Live'
says '>core<'
says '>work<'
says '>Other folders<'
says 'class="hp-node" data-state="working"'
says 'class="hp-node" data-state="blocked"'
says 'alpha-s'
says 'beta-s'
says 'blocked'
says '1 subagent running, 1 finished today'
says 'scan the repo'
says 'read the docs'
lacks 'yesterday only'
says 'general-purpose'
says 'class="hp-arc"'
says 'marker-end="url(#hp-arrow)"'
says 'ping about the release'
says 'alpha-s &rarr; beta-s'
says 'ghost'
says '(not a running session)'
lacks 'too old to show'
lacks 'to my own subagent'
says 'no Claude session file matches this folder'
says 'data-hp-refresh="30"'
says 'Source: herdr'
for f in /live /live.json / /dashboards /sessions; do
  get "$f"
  if grep -qF -e "$BODY" -e "$USERTEXT" -e KEY-SENTINEL "$OUT"; then bad "$f shows a message body, user text or a key"; else ok "$f shows no message body, user text or key"; fi
done
get /live.json
code_is 200 "/live.json"
hsays "application/json"
is "$(jq -r '.backend' "$OUT")" "herdr" "live.json: the backend"
is "$(jq -r '.clusters | join(",")' "$OUT")" "core,work,Other folders" "live.json: clusters, other folders last"
is "$(jq -r '.sessions | length' "$OUT")" "3" "live.json: three sessions"
is "$(jq -r '.messages | map(.summary) | join("|")' "$OUT")" "to nobody running|ping about the release" "live.json: the messages in the window, newest first, none for a subagent"
is "$(jq -r '.messages[1].to_name' "$OUT")" "beta-s" "live.json: a message resolves to a running session"
is "$(jq -r '[.messages[] | keys[]] | unique | join(",")' "$OUT")" "at,from,from_name,summary,to,to_name" "live.json: a message has no body field"
is "$(jq -r '.sessions[] | select(.name == "alpha-s") | .subagents | [.running, .finished_today] | join(",")' "$OUT")" "1,1" "live.json: subagent counts"
# the herdr workspaces unreadable: clustered by brain
mv "$WORK/herdr.spaces" "$WORK/herdr.spaces.off"
get /live
says '>alpha-site<'
says '>beta<'
mv "$WORK/herdr.spaces.off" "$WORK/herdr.spaces"

banner "(9) usage from ccusage"
get /live
says '>Usage<'
says '$12.50'
says '2.5 M tokens'
says '5-hour block'
says '$4.25'
says '180 min left'
says 'Source: ccusage'
printf '{"blocks":[]}\n' > "$WORK/ccusage.blocks"
get /live
says 'none is active right now'
rm -f "$WORK/ccusage.blocks"
get /live
says '5-hour block'
says 'unavailable'
printf 'garbage' > "$WORK/ccusage.daily"
get /live
says 'usage unavailable'
says 'did not give a usable answer'
rm -f "$WORK/ccusage.daily"
get /live
says 'usage unavailable'

banner "(10) tmux, and no backend"
mv "$WORK/herdr.agents" "$WORK/herdr.agents.off"
: > "$WORK/tmux.up"
get /live
code_is 200 "/live over tmux"
says 'tmux'
says '>alpha-site<'
says 'tmux cannot say whether a session is working or blocked'
rm -f "$WORK/tmux.up"
get /live
code_is 200 "/live with no backend"
says 'No session backend'
says 'not checked'
get /live.json
is "$(jq -r '.backend' "$OUT")" "none" "live.json says none"
mv "$WORK/herdr.agents.off" "$WORK/herdr.agents"

banner "(10b) ccusage, herdr and tmux not installed"
PORT2="$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')"
mkdir -p "$WORK/state2"
CC_STATE="$WORK/state2" CC_CONSOLE_PORT="$PORT2" CC_SESSIONS_CCUSAGE="$WORK/none" CC_SESSIONS_HERDR="$WORK/none" CC_SESSIONS_TMUX="$WORK/none" \
  CC_HOMEPAGE_TAILSCALE="$WORK/none" CC_HOMEPAGE_GCAL="$WORK/none" console serve > "$WORK/server2.log" 2>&1 &
SERVER2_PID=$!
n=0
until curl -s -o /dev/null --max-time 2 "http://127.0.0.1:$PORT2/state.json" || [ "$n" -ge 100 ]; do n=$((n + 1)); sleep 0.1; done
packs '"homepage", "google", "fleet"'
CODE="$(curl -s --max-time 20 -D "$HDR" -o "$OUT" -w '%{http_code}' "http://127.0.0.1:$PORT2/live")"
code_is 200 "/live with no tool installed"
says 'usage unavailable'
says 'ccusage is not installed'
says 'No session backend'
CODE="$(curl -s --max-time 20 -D "$HDR" -o "$OUT" -w '%{http_code}' "http://127.0.0.1:$PORT2/")"
code_is 200 "Home with gcal and tailscale not installed"
says 'gcal is not installed'
says 'tailscale is not installed'
says 'not checked'
kill "$SERVER2_PID" 2> /dev/null
packs '"homepage"'

banner "(11) the safety model is unchanged"
get /live -H 'Host: evil.example'
code_is 421 "/live with a foreign Host"
get /live.json -H 'Host: evil.example'
code_is 421 "/live.json with a foreign Host"
get /live -X POST -d 'x=1'
code_is 405 "POST to /live"
get /live -H "Origin: https://evil.example"
hlacks "access-control"
hsays "connect-src 'self'"
hsays "default-src 'none'"
hlacks "unsafe-inline"
hlacks "unsafe-eval"
hlacks "http://"
hlacks "https://"
is "$(hashes_match)" "yes" "/live: the style and script are allowed by their hashes"
if grep -qE '(src|href)="https?://' "$OUT" || grep -qE '<(img|iframe|link|object|embed)[ >]' "$OUT"; then bad "/live loads something from outside"; else ok "/live loads nothing from outside"; fi
get /
if grep -qE '(src)="https?://' "$OUT" || grep -qE '<(img|iframe|link|object|embed)[ >]' "$OUT" || grep -q ' style="' "$OUT" || grep -q ' on[a-z]*="' "$OUT"; then bad "Home loads something from outside or has an inline style or handler"; else ok "Home loads nothing from outside, no inline style or handler"; fi
TOKEN="$(cat "$CC_STATE/console.token")"
CODE="$(curl -s --max-time 10 -o "$OUT" -w '%{http_code}' -X POST -H 'Content-Type: application/json' -H "Origin: $BASE" --data-binary '{"do":"question.accept","args":{}}' "$BASE/act")"
is "$CODE" "403" "/act without the token is refused"
CODE="$(curl -s --max-time 10 -o "$OUT" -w '%{http_code}' -X POST -H 'Content-Type: application/json' -H "Origin: $BASE" -H "X-Console-Token: $TOKEN" --data-binary '{"do":"homepage.anything","args":{}}' "$BASE/act")"
is "$CODE" "400" "the pack added no action"
# the Claude button is the console's session.open, and it works through /act
CODE="$(curl -s --max-time 30 -o "$OUT" -w '%{http_code}' -X POST -H 'Content-Type: application/json' -H "Origin: $BASE" -H "X-Console-Token: $TOKEN" \
  --data-binary '{"do":"open.folder","args":{"brain":"alpha-site"}}' "$BASE/act")"
[ "$CODE" = 200 ] || [ "$CODE" = 422 ] && ok "open.folder answers through the console's own /act ($CODE)" || bad "open.folder: $CODE"

banner "(12) console open live"
: > "$WORK/opener.log"
console open live > "$OUT" 2>&1
is "$?" "0" "console open live with the pack on"
grep -qF "/live" "$WORK/opener.log" && ok "the opener got the /live address" || bad "opener log: $(cat "$WORK/opener.log")"
packs ""
console open live > "$OUT" 2>&1
is "$?" "2" "console open live with the pack off is a usage error"

banner "(13) the pack's stylesheet uses variables only"
if grep -qiE '#[0-9a-f]{3,8}\b' packs/homepage/lib/style.css; then bad "a hex colour in packs/homepage/lib/style.css"; else ok "no hex colour in the pack's stylesheet"; fi
if grep -qE '^\s*--[a-z0-9-]+\s*:' packs/homepage/lib/style.css; then bad "the pack's stylesheet defines a token"; else ok "the pack's stylesheet defines no token of its own"; fi

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
