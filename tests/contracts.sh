#!/usr/bin/env bash
# tests/contracts.sh — the seven files (docs/CONTRACTS.md): lib/contracts.py against fixtures, then the
# CLIs that read and write them: brains, tasks, notify, `dashboard check` and map-check's reader.
#
# Usage: ./tests/contracts.sh
#
# Everything runs in a throwaway CC_HOME, CC_STATE and work folder; a stub `osascript` is first on the
# PATH of every call, so no case can show a banner. The readers' fixtures (good, bad, stale and newer for
# each, TASKS.md round trips, the two writers) are in tests/contracts_readers.py.
#
# Cases: (1) readers · (2) brains list, add, remove, suggest · (3) tasks list and check · (4) notify ·
# (5) dashboard check · (6) map-check reads the machine record through contracts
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

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-contracts-test.XXXXXX")" && pwd -P)"
. tests/home.sh
CC_STATE="$WORK/state"
export CC_STATE
unset XDG_STATE_HOME CC_NOTIFY_BANNER CC_NOTIFY_FROM
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
check_exit() { if [ "$1" = "$2" ]; then ok "exit $2"; else bad "exit: want $1, got $2 ($(head -c 300 "$OUT" 2> /dev/null))"; fi; }
says() { if grep -qF -- "$1" "$OUT"; then ok "says: $1"; else bad "no '$1' in: $(head -c 300 "$OUT")"; fi; }
lacks() { if grep -qF -- "$1" "$OUT"; then bad "has '$1'"; else ok "no: $1"; fi; }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }

# A stub osascript, first on the PATH of every call, that logs what it was asked and shows nothing.
mkdir -p "$WORK/stub"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/osascript.log"\n' "$WORK" > "$WORK/stub/osascript"
chmod +x "$WORK/stub/osascript"
PATH="$ROOT/bin:$WORK/stub:$PATH"
OUT="$WORK/out.txt"
run() { "$@" > "$OUT" 2>&1; }

printf '\n(1) the readers: good, bad, stale and newer fixtures\n'
if uv run --script tests/contracts_readers.py "$ROOT" > "$WORK/readers.txt" 2>&1; then
  ok "$(tail -1 "$WORK/readers.txt")"
else
  bad "contracts_readers.py"
  grep -E 'FAIL|Error|Traceback' "$WORK/readers.txt" | head -20 >&2
fi

printf '\n(2) brains\n'
cp templates/instance/brains.toml "$CC_HOME/brains.toml"
printf '# my own comment\n' >> "$CC_HOME/brains.toml"
mkdir -p "$WORK/p/site" "$WORK/p/api" "$WORK/p/bare"
echo "# site" > "$WORK/p/site/CLAUDE.md"
printf '## Now\n- [ ] ship it 📅 2026-12-01\n- [ ] second\n\n## Next\n- [ ] later thing\n\n## Done\n- [x] old ✅ 2026-01-01\n' > "$WORK/p/site/TASKS.md"
echo "# api" > "$WORK/p/api/CLAUDE.md"
printf '## Next\n- [ ] one\n## Later\n- [ ] two #idea\n' > "$WORK/p/api/TASKS.md"

run brains list --json
check_exit 0 $?
is "$(jq -r '.brains | map(.name) | join(",")' "$OUT")" "claude-computer" "only the instance, before anything is added"
run brains add "$WORK/p/site" --note "the website"
check_exit 0 $?
says "added site"
run brains add "$WORK/p/api" --name backend --kind service
check_exit 0 $?
run brains add "$WORK/p/site"
check_exit 2 $?
says "already registered"
run brains add "$WORK/p/other" --name site
check_exit 2 $?
run brains add "$WORK/p/site" --name another
check_exit 2 $?
says "already registered as"
run brains add "$WORK/nope"
check_exit 2 $?
run brains add "$CC_HOME"
check_exit 2 $?
says "never listed"
run brains add "$WORK/p/bare" --name bare
check_exit 0 $?
says "no CLAUDE.md"
run brains list --json
is "$(jq -r '.brains | map(.name) | join(",")' "$OUT")" "claude-computer,site,backend,bare" "the instance first, then the brains in order"
is "$(jq -c '.brains[1] | [.open, .now, .exists, .kind, .note]' "$OUT")" '[3,2,true,"project","the website"]' "site: open, Now, exists, kind, note"
is "$(jq -c '.brains[2] | [.open, .now, .kind]' "$OUT")" '[2,0,"service"]' "backend counts"
is "$(jq -r '.brains[3].tasks' "$OUT")" "missing" "a brain with no TASKS.md is 'missing', not zero"
is "$(jq -r '.brains[0].tasks' "$OUT")" "missing" "so is the instance"
run brains list
says "site"
says "3 open, 2 now"
grep -q '^# my own comment' "$CC_HOME/brains.toml" && grep -q '^# brains.toml' "$CC_HOME/brains.toml" && ok "comments survive add" || bad "comments lost on add"
run brains remove bare
check_exit 0 $?
run brains remove ghost
check_exit 2 $?
run brains remove claude-computer
check_exit 2 $?
grep -q 'bare' "$CC_HOME/brains.toml" && bad "bare still in brains.toml" || ok "bare is gone from brains.toml"
grep -q '^# my own comment' "$CC_HOME/brains.toml" && grep -q 'name = "backend"' "$CC_HOME/brains.toml" && ok "comments and other brains survive remove" || bad "remove damaged the file"
is "$(grep -c '^\[\[brain\]\]' "$CC_HOME/brains.toml")" "2" "two brains left"
# a [brain.links] table goes with its brain
printf '\n[[brain]]\nname = "linked"\npath = "%s"\n\n[brain.links]\ndocs = "https://example.com"\n\n[[brain]]\nname = "after"\npath = "/srv/after"\n' "$WORK/p/bare" >> "$CC_HOME/brains.toml"
run brains remove linked
check_exit 0 $?
grep -q 'example.com' "$CC_HOME/brains.toml" && bad "the links table stayed" || ok "its [brain.links] went with it"
grep -q 'name = "after"' "$CC_HOME/brains.toml" && ok "the next brain is untouched" || bad "the next brain was removed"
run brains remove after
# suggest: unregistered folders with a CLAUDE.md, three levels deep, not dot folders, node_modules or worktrees
mkdir -p "$WORK/p/extra"
echo "# extra" > "$WORK/p/extra/CLAUDE.md"
mkdir -p "$WORK/s/a/b/c/d" "$WORK/s/.hidden" "$WORK/s/node_modules/pkg" "$WORK/s/wt" "$WORK/s/new1" "$WORK/s/deep/x/y" "$WORK/s/deep/x/y/z"
for d in s/a/b/c s/a/b/c/d s/.hidden s/node_modules/pkg s/new1 s/deep/x/y s/deep/x/y/z; do echo "# x" > "$WORK/$d/CLAUDE.md"; done
echo "gitdir: /elsewhere" > "$WORK/s/wt/.git"
echo "# wt" > "$WORK/s/wt/CLAUDE.md"
mkdir -p "$WORK/s/p"
cp -R "$WORK/p/site" "$WORK/s/p/site"
run brains suggest --root "$WORK/s" --root "$WORK/p"
check_exit 0 $?
says "$WORK/s/new1"
says "$WORK/s/a/b/c"
says "$WORK/s/deep/x/y"
lacks "$WORK/s/a/b/c/d"
lacks "$WORK/s/deep/x/y/z"
lacks ".hidden"
lacks "node_modules"
lacks "/wt"
says "$WORK/p/extra"
lacks "$WORK/p/api"
lacks "$WORK/p/site"
before="$(cksum < "$CC_HOME/brains.toml")"
run brains suggest --root "$WORK/s" --json
is "$(jq -r 'length' "$OUT")" "4" "suggest --json lists the same four (s/new1, s/a/b/c, s/deep/x/y, s/p/site)"
is "$(cksum < "$CC_HOME/brains.toml")" "$before" "suggest never writes"
run brains suggest --root "$WORK/none"
check_exit 2 $?
printf '[[brain\n' > "$CC_HOME/brains.toml"
run brains list
check_exit 1 $?
says "broken"
run brains add "$WORK/p/api"
check_exit 1 $?
is "$(cat "$CC_HOME/brains.toml")" "[[brain" "a broken brains.toml is never overwritten"
rm -f "$CC_HOME/brains.toml"
run brains add "$WORK/p/site"
check_exit 0 $?
is "$(grep -c '^\[\[brain\]\]' "$CC_HOME/brains.toml")" "1" "add creates brains.toml when there is none"
run brains add "$WORK/p/api" --name backend

printf '\n(3) tasks\n'
printf '## Now\n- [ ] home task #inst\n' > "$CC_HOME/TASKS.md"
run tasks list --json
check_exit 0 $?
is "$(jq -c '.tasks | map([.brain, .section, .text])' "$OUT")" '[["claude-computer","Now","home task"],["site","Now","ship it"],["site","Now","second"],["site","Next","later thing"],["backend","Next","one"],["backend","Later","two"]]' "every brain, open tasks only, the instance first"
is "$(jq -c '.tasks[0].tags' "$OUT")" '["inst"]' "tags"
run tasks list --brain backend
is "$(wc -l < "$OUT" | tr -d ' ')" "2" "--brain"
says "idea"
run tasks list --section Done
says "old"
lacks "ship it"
run tasks list --section Soon
check_exit 2 $?
run tasks list --brain ghost
check_exit 2 $?
run tasks list --due --json
is "$(jq -c '.tasks | map([.brain, .due])' "$OUT")" '[["site","2026-12-01"]]' "--due keeps tasks with a date"
printf '## Now\n- [ ] b 📅 2026-12-05\n- [ ] a 📅 2026-12-02\n' > "$WORK/p/api/TASKS.md"
run tasks list --due --json
is "$(jq -r '.tasks | map(.due) | join(",")' "$OUT")" "2026-12-01,2026-12-02,2026-12-05" "--due sorts soonest first"
rm "$CC_HOME/TASKS.md"
run tasks list --json
is "$(jq -r '.brains["claude-computer"]' "$OUT")" "missing" "a brain with no TASKS.md is reported as missing"
GOOD="$WORK/p/site"
run tasks check "$GOOD"
check_exit 0 $?
printf '## Now\n- [ ] fine\n- [x]oops\n- [ ] late 📅 2026-02-30\n\n## Wishes\n- [ ] x\n' > "$WORK/bad-tasks.md"
run tasks check "$WORK/bad-tasks.md"
check_exit 1 $?
says "bad-tasks.md:3: bad checkbox"
says "bad-tasks.md:4: bad date"
says "bad-tasks.md:6: unknown section 'Wishes'"
run tasks check "$WORK/bad-tasks.md" --json
is "$(jq -r '.problems | map(.kind) | join(",")' "$OUT")" "checkbox,date,section" "check --json"
run tasks check "$WORK/p/bare"
check_exit 5 $?
(cd "$WORK/p/site" && tasks check) > "$OUT" 2>&1
check_exit 0 $?

printf '\n(4) notify\n'
rm -f "$WORK/osascript.log"
run notify tail
check_exit 0 $?
is "$(wc -c < "$OUT" | tr -d ' ')" "0" "tail of no log prints nothing"
run notify "build finished"
check_exit 0 $?
[ ! -e "$WORK/osascript.log" ] && ok "a plain message shows no banner" || bad "a banner for a plain message"
run notify 'disk "full" \ now' --urgent --href https://example.com/x --brain site --from backup
check_exit 0 $?
grep -qF 'display notification' "$WORK/osascript.log" && ok "an urgent message calls osascript" || bad "no banner for an urgent message"
grep -qF '\"full\" \\ now' "$WORK/osascript.log" && ok "quotes and backslashes are escaped for AppleScript" || bad "AppleScript text not escaped: $(cat "$WORK/osascript.log")"
is "$(wc -l < "$CC_STATE/notify.jsonl" | tr -d ' ')" "2" "both messages are in the log"
is "$(sed -n 2p "$CC_STATE/notify.jsonl" | jq -c '[.v, .from, .brain, .urgent, .href, .text]')" '[1,"backup","site",true,"https://example.com/x","disk \"full\" \\ now"]' "the entry's fields"
is "$(sed -n 1p "$CC_STATE/notify.jsonl" | jq -c '[.from, .brain, .urgent, .href]')" '["cli","",false,null]' "defaults: from cli, no brain, not urgent, no link"
# the log is written before delivery: a banner that fails changes nothing
printf '#!/bin/sh\nexit 1\n' > "$WORK/stub/osascript"
run notify "still logged" --urgent
check_exit 0 $?
says "the banner failed"
is "$(wc -l < "$CC_STATE/notify.jsonl" | tr -d ' ')" "3" "a failed banner still leaves the message in the log"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/osascript.log"\n' "$WORK" > "$WORK/stub/osascript"
rm -f "$WORK/osascript.log"
CC_NOTIFY_BANNER=off run notify "quiet" --urgent
[ ! -e "$WORK/osascript.log" ] && ok "CC_NOTIFY_BANNER=off: no banner" || bad "banner despite CC_NOTIFY_BANNER=off"
CC_NOTIFY_FROM=nightly run notify "from env"
is "$(tail -1 "$CC_STATE/notify.jsonl" | jq -r .from)" "nightly" "CC_NOTIFY_FROM"
(cd "$WORK/p/site" && notify "in a brain") > "$OUT" 2>&1
is "$(tail -1 "$CC_STATE/notify.jsonl" | jq -r .brain)" "site" "the brain is the registered folder you are in"
run notify send tail
is "$(tail -1 "$CC_STATE/notify.jsonl" | jq -r .text)" "tail" "send: the word tail is a message"
run notify
check_exit 2 $?
run notify "  "
check_exit 2 $?
run notify tail -n 2
is "$(wc -l < "$OUT" | tr -d ' ')" "2" "tail -n 2"
says "[cli] tail"
run notify tail --json -n 1
is "$(jq -c '[.status, (.entries | length)]' "$OUT")" '["ok",1]' "tail --json"
# bad lines in the log are reported, never fatal
echo "garbage" >> "$CC_STATE/notify.jsonl"
run notify tail --json -n 1
check_exit 0 $?
is "$(jq -r .status "$OUT")" "broken" "a bad line makes the log 'broken' and the good lines still show"
i=0
while [ $i -lt 2100 ]; do printf '{"v":1,"at":"2026-12-01T00:00:00+00:00","host":"h","from":"f","brain":"","text":"n%s","urgent":false,"href":null}\n' "$i"; i=$((i + 1)); done > "$CC_STATE/notify.jsonl"
run notify "last"
is "$(wc -l < "$CC_STATE/notify.jsonl" | tr -d ' ')" "2000" "the log is trimmed to 2,000 lines"
is "$(tail -1 "$CC_STATE/notify.jsonl" | jq -r .text)" "last" "the newest line is kept"
mkdir -p "$WORK/notify-fail"
chmod 500 "$WORK/notify-fail"
CC_STATE="$WORK/notify-fail/x" run notify "cannot write"
rc=$?
if [ "$(id -u)" = 0 ]; then ok "(root can write anywhere; the unwritable-log case is skipped)"; else check_exit 1 $rc; fi
chmod 700 "$WORK/notify-fail"

printf '\n(5) dashboard check\n'
mkdir -p "$WORK/proj"
run dashboard --dir "$WORK/proj" check
check_exit 5 $?
run dashboard --dir "$WORK/proj" init "A task" --task a=First
run dashboard --dir "$WORK/proj" question q1 "Which?" --default "this one" --hold
run dashboard --dir "$WORK/proj" check
check_exit 0 $?
says "valid version 1"
before="$(cksum < "$WORK/proj/.dashboard/state.json")"
run dashboard --dir "$WORK/proj" check
is "$(cksum < "$WORK/proj/.dashboard/state.json")" "$before" "check writes nothing"
S="$WORK/proj/.dashboard/state.json"
cp "$S" "$WORK/state.good"
jq '.questions[0] += {resolution: "accepted", answered_at: "2026-11-29T11:00:00+00:00", answered_via: "chat", acked_at: "2026-11-29T11:05:00+00:00"}' "$WORK/state.good" > "$S"
run dashboard --dir "$WORK/proj" check
check_exit 0 $?
jq '.questions[0].resolution = "maybe" | .tasks[0].status = "nope"' "$WORK/state.good" > "$S"
run dashboard --dir "$WORK/proj" check
check_exit 1 $?
says "resolution must be one of"
says "status must be one of"
jq '.version = 2' "$WORK/state.good" > "$S"
run dashboard --dir "$WORK/proj" check
check_exit 1 $?
says "newer"
echo "{" > "$S"
run dashboard --dir "$WORK/proj" check
check_exit 1 $?
says "not JSON"

printf '\n(6) map-check reads the machine record through contracts\n'
run map-check --host nobody --only ports
check_exit 5 $?
run map-check --help
check_exit 0 $?
is "$(grep -c 'def frontmatter\|def checked_section\|def plain_section' bin/map-check)" "0" "map-check has no parser of its own"
is "$(grep -c '= contracts\.' bin/map-check)" "3" "it uses the three from contracts"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
