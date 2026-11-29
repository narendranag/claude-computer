#!/usr/bin/env bash
# tests/tasks-write.sh — bin/tasks add, done, undone, move, edit and remove: what the console's buttons call.
#
# Usage: ./tests/tasks-write.sh
#
# Everything runs in a throwaway CC_HOME and work folder with two brains. The cases that matter most are
# the ones about bytes: a write changes the one task's lines and nothing else, so each case compares the
# file with what it was.
#
# Cases: (1) add, done, undone, move, edit and remove, each undone by its inverse to the same bytes ·
# (2) --json: the new checksum, the line, the prior values · (3) --sha: right, stale, malformed, absent ·
# (4) unknown lines kept: comments, fences, other sections, bad checkboxes, links, notes under a task ·
# (5) a file with CRLF line ends and no newline at the end · (6) a missing section is made ·
# (7) refusals and exit codes · (8) a brain named by a folder inside it · (9) no temp files left, and
# `tasks list` and `tasks check` still read the result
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
command -v jq > /dev/null || { echo "jq is required" >&2; exit 1; }
command -v python3 > /dev/null || { echo "python3 is required" >&2; exit 1; }

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-tasks-write-test.XXXXXX")" && pwd -P)"
. tests/home.sh
CC_STATE="$WORK/state"
export CC_STATE
unset XDG_STATE_HOME
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
check_exit() { if [ "$1" = "$2" ]; then ok "exit $2"; else bad "exit: want $1, got $2 ($(head -c 300 "$OUT" 2> /dev/null))"; fi; }
says() { if grep -qF -- "$1" "$OUT"; then ok "says: $1"; else bad "no '$1' in: $(head -c 300 "$OUT")"; fi; }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }

PATH="$ROOT/bin:$PATH"
OUT="$WORK/out.txt"
run() { "$@" > "$OUT" 2>&1; }
sha_of() { python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
same() { if cmp -s "$1" "$2"; then ok "$3: the file is byte for byte as it was"; else bad "$3: the file differs: $(diff "$1" "$2" | head -6)"; fi; }

A="$WORK/alpha"
B="$WORK/beta"
mkdir -p "$A/sub" "$B"
printf '[[brain]]\nname = "alpha"\npath = "%s"\n\n[[brain]]\nname = "beta"\npath = "%s"\n' "$A" "$B" > "$CC_HOME/brains.toml"
# alpha: a plain file. beta: everything the parser keeps but does not list
printf '# Tasks\n\n## Now\n- [ ] ship it 📅 2026-12-02 #web\n  a note under it\n- [ ] second thing\n\n## Next\n- [ ] later thing\n\n## Later\n- [ ] one day #idea\n\n## Done\n- [x] old ✅ 2026-11-01\n' > "$A/TASKS.md"
cp "$A/TASKS.md" "$WORK/alpha.orig"
# shellcheck disable=SC2016
printf -- '---\ntitle: kept\n---\n# Tasks\n\n<!-- a comment\n- [ ] inside the comment\n-->\n## Now\n- [ ] real task\n- [] bad box stays\n- [a link](https://example.com) stays\n```\n- [ ] inside a fence\n```\n\n## Waiting\n- [ ] in an unknown section\n\n## Next\n- [ ] next one\n  indented note\n\nplain paragraph\n\n## Done\n- [x] finished ✅ 2026-11-01\n' > "$B/TASKS.md"
cp "$B/TASKS.md" "$WORK/beta.orig"

printf '\n(1) every write, undone by its inverse\n'
# alpha's lines: 4 ship it (5 its note) · 6 second thing · 9 later thing · 12 one day · 15 old (done)
S="$(sha_of "$A/TASKS.md")"
run tasks add alpha "write the docs #site" --section Next --due 2026-12-09 --sha "$S"
check_exit 0 $?
says "added alpha:10 (Next)"
grep -qxF -- '- [ ] write the docs #site 📅 2026-12-09' "$A/TASKS.md" && ok "the new line is in the file" || bad "$(cat "$A/TASKS.md")"
sed -n '/^## Next/,/^## Later/p' "$A/TASKS.md" | sed -n 3p | grep -qF 'write the docs' && ok "right after the section's last task" || bad "wrong place"
run tasks remove alpha 10
check_exit 0 $?
says "removed alpha"
same "$WORK/alpha.orig" "$A/TASKS.md" "add, then remove"

run tasks "done" alpha 4 --on 2026-12-01
check_exit 0 $?
grep -qxF -- '- [x] ship it 📅 2026-12-02 #web ✅ 2026-12-01' "$A/TASKS.md" && ok "ticked and stamped" || bad "$(sed -n 4p "$A/TASKS.md")"
grep -qxF -- '  a note under it' "$A/TASKS.md" && ok "the note under it is still there" || bad "note lost"
run tasks undone alpha 4
check_exit 0 $?
same "$WORK/alpha.orig" "$A/TASKS.md" "done, then undone"

run tasks "done" alpha 6
check_exit 0 $?
grep -qE -- '^- \[x\] second thing ✅ [0-9]{4}-[0-9]{2}-[0-9]{2}$' "$A/TASKS.md" && ok "done with no --on uses today" || bad "$(sed -n 6p "$A/TASKS.md")"
run tasks undone alpha 6
check_exit 0 $?
same "$WORK/alpha.orig" "$A/TASKS.md" "done with today's date, then undone"
run tasks undone alpha 15
check_exit 0 $?
grep -qxF -- '- [ ] old' "$A/TASKS.md" && ok "a finished task is unticked and its date removed" || bad "$(tail -1 "$A/TASKS.md")"
run tasks "done" alpha 15 --on 2026-11-01
same "$WORK/alpha.orig" "$A/TASKS.md" "undone, then done with its old date"

run tasks move alpha 6 Next
check_exit 0 $?
says "moved alpha:9 (Next)"
run tasks move alpha 9 Now
check_exit 0 $?
same "$WORK/alpha.orig" "$A/TASKS.md" "move to Next, then back"
run tasks move alpha 4 Later
check_exit 0 $?
sed -n '/^## Later/,/^## Done/p' "$A/TASKS.md" | grep -qxF '  a note under it' && ok "a task moves with the notes under it" || bad "$(cat "$A/TASKS.md")"
run tasks move alpha 11 Now
check_exit 0 $?
sed -n '/^## Now/,/^## Next/p' "$A/TASKS.md" | sed -n 2,3p | tr '\n' '|' | grep -q 'second thing|- \[ \] ship it' && ok "back at the end of Now" || bad "$(cat "$A/TASKS.md")"
cp "$WORK/alpha.orig" "$A/TASKS.md"

run tasks edit alpha 4 "ship it now"
check_exit 0 $?
grep -qxF -- '- [ ] ship it now 📅 2026-12-02 #web' "$A/TASKS.md" && ok "the words changed; the date and the tag after it stayed" || bad "$(sed -n 4p "$A/TASKS.md")"
run tasks edit alpha 4 "ship it"
same "$WORK/alpha.orig" "$A/TASKS.md" "edit, then edit back"
run tasks edit alpha 15 "old, edited"
grep -qxF -- '- [x] old, edited ✅ 2026-11-01' "$A/TASKS.md" && ok "editing a finished task keeps its tick and date" || bad "$(tail -1 "$A/TASKS.md")"
cp "$WORK/alpha.orig" "$A/TASKS.md"

printf '\n(2) --json\n'
run tasks add alpha "json task" --json
check_exit 0 $?
is "$(jq -r .sha256 "$OUT")" "$(sha_of "$A/TASKS.md")" "sha256 is the checksum of the file as written"
is "$(jq -r .line "$OUT")" "7" "the new task's line"
is "$(jq -r .section "$OUT")" "Now" "its section (the default is Now)"
is "$(jq -r .text "$OUT")" "json task" "its text"
is "$(jq -r .prior "$OUT")" "null" "an add has no prior"
tasks move alpha 7 Later --json > "$OUT" 2>&1
is "$(jq -r .prior.section "$OUT")" "Now" "a move reports where the task was"
is "$(jq -r .prior.line "$OUT")" "7" "…and on which line"
is "$(jq -r .section "$OUT")" "Later" "…and where it is"
L="$(jq -r .line "$OUT")"
tasks edit alpha "$L" "changed" --json > "$OUT" 2>&1
is "$(jq -r .prior.text "$OUT")" "json task" "an edit reports the old words"
tasks "done" alpha "$L" --on 2026-12-01 --json > "$OUT" 2>&1
is "$(jq -r .done_on "$OUT")" "2026-12-01" "done: the date"
tasks undone alpha "$L" --json > "$OUT" 2>&1
is "$(jq -r .prior.done_on "$OUT")" "2026-12-01" "undone reports the date it removed"
is "$(jq -r .done "$OUT")" "false" "…and is not done"
tasks remove alpha "$L" --json > "$OUT" 2>&1
is "$(jq -r .prior.full "$OUT")" "changed" "a remove reports what it removed"
is "$(jq -r .line "$OUT")" "null" "…and has no line"
same "$WORK/alpha.orig" "$A/TASKS.md" "the json round"

printf '\n(3) --sha\n'
S="$(sha_of "$A/TASKS.md")"
run tasks "done" alpha 4 --sha "$S"
check_exit 0 $?
cp "$A/TASKS.md" "$WORK/alpha.after-done"
run tasks "done" alpha 6 --sha "$S"
check_exit 1 $?
says "changed since you opened it; reload"
same "$WORK/alpha.after-done" "$A/TASKS.md" "a stale checksum writes nothing"
run tasks add alpha "x" --sha "$S"
check_exit 1 $?
run tasks edit alpha 6 "x" --sha "$S"
check_exit 1 $?
run tasks move alpha 6 Later --sha "$S"
check_exit 1 $?
run tasks remove alpha 6 --sha "$S"
check_exit 1 $?
run tasks undone alpha 4 --sha "$S"
check_exit 1 $?
same "$WORK/alpha.after-done" "$A/TASKS.md" "every write refuses a stale checksum"
run tasks "done" alpha 6 --sha "not-a-checksum"
check_exit 1 $?
run tasks "done" alpha 6 --sha "$(sha_of "$A/TASKS.md")"
check_exit 0 $?
cp "$WORK/alpha.orig" "$A/TASKS.md"
run tasks "done" alpha 6
check_exit 0 $?
cp "$WORK/alpha.orig" "$A/TASKS.md"

printf '\n(4) unknown lines are kept, byte for byte\n'
# beta's lines: 10 real task · 11 bad box · 12 link · 14 inside a fence · 7 inside a comment · 18 in an unknown section · 21 next one · 27 finished
run tasks add beta "a new one" --section Now
check_exit 0 $?
# only the one line is new: take it out, and the rest is as it was
grep -vxF -- '- [ ] a new one' "$B/TASKS.md" > "$WORK/beta.minus"
same "$WORK/beta.orig" "$WORK/beta.minus" "add changes one line"
NEWLINE="$(grep -nxF -- '- [ ] a new one' "$B/TASKS.md" | cut -d: -f1)"
is "$NEWLINE" "11" "it went after the last real task of Now, before the unlisted lines that follow"
run tasks remove beta "$NEWLINE"
same "$WORK/beta.orig" "$B/TASKS.md" "add, then remove"
run tasks "done" beta 10
check_exit 0 $?
is "$(diff "$WORK/beta.orig" "$B/TASKS.md" | grep -c '^[<>]')" "2" "done changes exactly one line"
run tasks undone beta 10
same "$WORK/beta.orig" "$B/TASKS.md" "done, then undone"
run tasks move beta 10 Next
check_exit 0 $?
is "$(grep -c '' "$B/TASKS.md")" "$(grep -c '' "$WORK/beta.orig")" "a move adds and loses no line"
for kept in '- [] bad box stays' '- [a link](https://example.com) stays' '- [ ] inside a fence' '- [ ] in an unknown section' '- [ ] inside the comment' 'plain paragraph' 'title: kept'; do
  grep -qxF -- "$kept" "$B/TASKS.md" && ok "kept: $kept" || bad "lost: $kept"
done
cp "$WORK/beta.orig" "$B/TASKS.md"
for line in 7 11 12 14 18 24; do
  run tasks "done" beta "$line"
  check_exit 5 $?
done
says "no task at line"
same "$WORK/beta.orig" "$B/TASKS.md" "a line that is a comment, a bad box, a link, a fence, an unlisted section or a paragraph is not a task, and nothing is written"
run tasks move beta 22 Now
check_exit 5 $?
run tasks move beta 21 Now
check_exit 0 $?
sed -n '/^## Now/,/^## Waiting/p' "$B/TASKS.md" | grep -qxF '  indented note' && ok "the note under a task moves with it" || bad "$(cat "$B/TASKS.md")"
cp "$WORK/beta.orig" "$B/TASKS.md"

printf '\n(5) CRLF line ends, and no newline at the end\n'
printf '## Now\r\n- [ ] one\r\n\r\n## Next\r\n- [ ] two' > "$A/TASKS.md"
cp "$A/TASKS.md" "$WORK/crlf.orig"
run tasks add alpha "three" --section Now
check_exit 0 $?
python3 -c 'import sys; b = open(sys.argv[1], "rb").read(); assert b == b"## Now\r\n- [ ] one\r\n- [ ] three\r\n\r\n## Next\r\n- [ ] two", b' "$A/TASKS.md" && ok "the new line uses the file's CRLF" || bad "$(od -c "$A/TASKS.md" | head -5)"
run tasks remove alpha 3
same "$WORK/crlf.orig" "$A/TASKS.md" "add, then remove, on CRLF"
run tasks add alpha "four" --section Next
check_exit 0 $?
python3 -c 'import sys; b = open(sys.argv[1], "rb").read(); assert b == b"## Now\r\n- [ ] one\r\n\r\n## Next\r\n- [ ] two\r\n- [ ] four\r\n", b' "$A/TASKS.md" && ok "after a last line with no newline, one is added first" || bad "$(od -c "$A/TASKS.md" | tail -4)"
printf '## Now\n- [ ] one\n- [ ] last' > "$A/TASKS.md"
run tasks "done" alpha 3 --on 2026-12-01
check_exit 0 $?
python3 -c 'import sys; b = open(sys.argv[1], "rb").read(); assert b == "## Now\n- [ ] one\n- [x] last ✅ 2026-12-01".encode(), b' "$A/TASKS.md" && ok "done on a last line with no newline adds none" || bad "$(od -c "$A/TASKS.md" | tail -3)"
run tasks undone alpha 3
python3 -c 'import sys; b = open(sys.argv[1], "rb").read(); assert b == b"## Now\n- [ ] one\n- [ ] last", b' "$A/TASKS.md" && ok "…and undone puts it back" || bad "$(od -c "$A/TASKS.md" | tail -3)"

printf '\n(6) a section that is not there is made\n'
printf '# Tasks\n\n## Now\n- [ ] one\n' > "$A/TASKS.md"
run tasks add alpha "later one" --section later
check_exit 0 $?
is "$(cat "$A/TASKS.md")" "$(printf '# Tasks\n\n## Now\n- [ ] one\n\n## Later\n- [ ] later one')" "a heading at the end, after a blank line (section names ignore case)"
run tasks move alpha 4 Done
check_exit 0 $?
tail -3 "$A/TASKS.md" | grep -qxF '## Done' && ok "a move into a missing section makes it too" || bad "$(cat "$A/TASKS.md")"
printf '' > "$A/TASKS.md"
run tasks add alpha "into an empty file"
check_exit 0 $?
is "$(cat "$A/TASKS.md")" "$(printf '## Now\n- [ ] into an empty file')" "an empty file gets a Now section"

printf '\n(7) refusals and exit codes\n'
cp "$WORK/alpha.orig" "$A/TASKS.md"
run tasks add nobody "x"
check_exit 5 $?
says "no brain"
rm "$B/TASKS.md"
run tasks add beta "x"
check_exit 5 $?
says "no TASKS.md"
cp "$WORK/beta.orig" "$B/TASKS.md"
run tasks add alpha "x" --section Soon
check_exit 2 $?
says "one of Now, Next, Later, Done"
run tasks add alpha "   "
check_exit 2 $?
says "needs text"
run tasks add alpha "ends 📅 2026-01-01"
check_exit 2 $?
run tasks add alpha "done ✅ 2026-01-01"
check_exit 2 $?
run tasks add alpha "x" --due 2026-13-45
check_exit 2 $?
says "YYYY-MM-DD"
run tasks add alpha "x" --due tomorrow
check_exit 2 $?
run tasks "done" alpha 4 --on yesterday
check_exit 2 $?
run tasks "done" alpha 99
check_exit 5 $?
run tasks "done" alpha 3
check_exit 5 $?
says "no task at line"
run tasks "done" alpha four
check_exit 2 $?
run tasks "done" alpha 15
check_exit 1 $?
says "already done"
run tasks undone alpha 4
check_exit 1 $?
says "not done"
run tasks move alpha 4 Now
check_exit 1 $?
says "already in Now"
run tasks move alpha 4 Soon
check_exit 2 $?
run tasks bogus
check_exit 2 $?
printf '\xff\xfe not utf-8\n' > "$A/TASKS.md"
run tasks add alpha "x"
check_exit 1 $?
says "broken"
cp "$WORK/alpha.orig" "$A/TASKS.md"
run tasks add alpha "multi
line"
grep -qxF -- '- [ ] multi line' "$A/TASKS.md" && ok "a line break in the text becomes a space" || bad "$(tail -4 "$A/TASKS.md")"
cp "$WORK/alpha.orig" "$A/TASKS.md"
run tasks add alpha -- "-starts with a dash"
check_exit 0 $?
grep -qxF -- '- [ ] -starts with a dash' "$A/TASKS.md" && ok "text may start with a dash after --" || bad "$(tail -4 "$A/TASKS.md")"
cp "$WORK/alpha.orig" "$A/TASKS.md"

printf '\n(8) a brain by a folder inside it\n'
run tasks add "$A/sub" "from a folder"
check_exit 0 $?
grep -qxF -- '- [ ] from a folder' "$A/TASKS.md" && ok "the nearest registered folder at or above" || bad "not added"
run tasks add "$WORK" "outside every brain"
check_exit 5 $?
cp "$WORK/alpha.orig" "$A/TASKS.md"

printf '\n(9) nothing left behind, and the readers still read it\n'
tasks add alpha "one more #t" --due 2026-12-24 > /dev/null 2>&1
is "$(find "$A" -maxdepth 1 -name '.TASKS*' | wc -l | tr -d ' ')" "0" "no temp file is left in the brain's folder"
run tasks check "$A"
check_exit 0 $?
run tasks list --brain alpha --json
check_exit 0 $?
is "$(jq -r '[.tasks[] | select(.text == "one more")] | length' "$OUT")" "1" "list sees the new task"
is "$(jq -r '[.tasks[] | select(.text == "one more")][0].due' "$OUT")" "2026-12-24" "…with its date"
is "$(jq -r '[.tasks[] | select(.text == "one more")][0].tags | join(",")' "$OUT")" "t" "…and its tag"
run tasks --help
check_exit 0 $?
says "tasks edit BRAIN LINE"
says "--sha"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
