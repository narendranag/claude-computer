#!/usr/bin/env bash
# packs/fleet/tests/fleet.sh — fleet, fleet-probe and `map-check --probe`, offline, against a stand-in `ssh`.
# Nothing here reaches a real machine, a real tailnet or a real instance.
#
# Usage: ./packs/fleet/tests/fleet.sh
#
# The stand-in `ssh` records its arguments and everything it is sent on stdin, then either answers with a canned
# probe or runs the probe locally with `sh -s`, as a far machine would. Every case below uses it, so a test can
# say exactly what was sent over ssh.
#
# Cases: (1) --help, and usage errors (exit 2): no command, no --role, a bad host, an alias with user@, a flag as a
# host · (2) the probe: its sections parse, `###END` closes it, it writes nothing (no redirect but /dev/null) ·
# (3) `add`: FLEET.md is made from the template, the row and the record are written, the record is one `contracts`
# reads as ok, dated, with (checked) jobs and ports · (4) nothing is ever written to a remote: each ssh call has
# exactly the probe's arguments and sent exactly the probe script · (5) `add` again keeps the row and a record
# someone edited · (6) `list` and `list --json`: yes, no and not checked, the record's age · (7) `check`: no
# drift, drift in a port, a host that cannot be reached (75), a host with no record, a section the probe could not
# take, the summary it writes · (8) an unknown host exits 5, and so does a missing FLEET.md · (9) a Linux box (systemd
# jobs), and a hostile process name stays text · (10) `add` for this Mac needs no ssh · (11) `map-check --probe`
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile, no ${x^^}.
# SC2015: `ok` and `bad` never fail, so A && ok || bad is if-then-else here.
# SC2016: the stubs are written single-quoted on purpose; they expand when they run.
# SC2059: gen_probe's second argument is a printf format on purpose (it carries the tabs).
# shellcheck disable=SC2015,SC2016,SC2059
set -uo pipefail

cd -P "$(dirname "$0")/../../.." || exit 1
ROOT="$PWD"
BIN="$ROOT/packs/fleet/bin"
command -v uv > /dev/null || { echo "uv is required (fleet and map-check are uv scripts)" >&2; exit 1; }
command -v jq > /dev/null || { echo "jq is required" >&2; exit 1; }
command -v python3 > /dev/null || { echo "python3 is required" >&2; exit 1; }
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-fleet-test.XXXXXX")" && pwd -P)"
. tests/home.sh
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
is()  { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
has() { if grep -qF -- "$1" "$2"; then ok "$3"; else bad "$3: no '$1' in $(head -c 400 "$2" | tr '\n' '|')"; fi; }
lacks() { if grep -qF -- "$1" "$2"; then bad "$3: has '$1'"; else ok "$3"; fi; }
banner() { printf '\n%s\n' "== $1"; }

export CC_STATE="$WORK/state"
export HOME="$WORK/home"
mkdir -p "$HOME"
unset XDG_STATE_HOME
STUBDIR="$WORK/ssh"
mkdir -p "$STUBDIR/bin"
export STUBDIR
cat > "$STUBDIR/bin/ssh" <<'STUBEOF'
#!/bin/sh
n=$(( $(cat "$STUBDIR/n" 2> /dev/null || echo 0) + 1 ))
echo "$n" > "$STUBDIR/n"
echo "$*" > "$STUBDIR/args.$n"
cat > "$STUBDIR/stdin.$n"
case "$*" in *down-box*) exit 255 ;; esac
if [ -n "${STUB_CANNED:-}" ] && [ -f "$STUB_CANNED" ]; then cat "$STUB_CANNED"; exit 0; fi
sh -s < "$STUBDIR/stdin.$n"
STUBEOF
chmod +x "$STUBDIR/bin/ssh"
export PATH="$STUBDIR/bin:$ROOT/bin:$PATH"
calls() { cat "$STUBDIR/n" 2> /dev/null || echo 0; }
OUT="$WORK/out"
ERR="$WORK/err"
run() { "$@" > "$OUT" 2> "$ERR" < /dev/null; return $?; }
HOSTNAME_ME="$(python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); import cc; print(cc.host())' "$ROOT/lib")"
# read_machine of a record, as `<status> <host> <headings>`
record_state() {
  python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); import contracts, cc
r = contracts.read_machine(cc.machine_file(sys.argv[2]))
print(r.status, (r.data or {}).get("frontmatter", {}).get("host", ""), "|".join(sorted((r.data or {}).get("checked", {}))))' "$ROOT/lib" "$1"
}

banner "(1) --help and usage errors"
run "$BIN/fleet" --help; is "$?" 0 "fleet --help"
has "Usage:" "$OUT" "fleet --help has Usage"
run "$BIN/fleet" add --help; is "$?" 0 "fleet add --help"
run "$BIN/fleet-probe" --help; is "$?" 0 "fleet-probe --help"
has "Exit codes:" "$OUT" "fleet-probe --help has Exit codes"
run "$BIN/fleet"; is "$?" 2 "no command"
run "$BIN/fleet" add box1; is "$?" 2 "add without --role"
run "$BIN/fleet" add 'bad host' --role x; is "$?" 2 "a host with a space"
run "$BIN/fleet" add box1 --role x --ssh 'someone@box1'; is "$?" 2 "an alias with user@ is refused"
has ".ssh/config" "$ERR" "it says where the user is set"
run "$BIN/fleet" add -- -oProxyCommand=x --role x; is "$?" 2 "a host that is a flag"
run "$BIN/fleet-probe" -x; is "$?" 2 "fleet-probe: an unknown option"
run "$BIN/fleet-probe" 'a b'; is "$?" 2 "fleet-probe: a bad name"
run "$BIN/fleet-probe" one two; is "$?" 2 "fleet-probe: two hosts"
is "$(calls)" 0 "none of that reached ssh"

banner "(8a) no FLEET.md yet"
run "$BIN/fleet" list; is "$?" 5 "list: exit 5"
has "fleet add" "$ERR" "it says how to start"
run "$BIN/fleet" check; is "$?" 5 "check: exit 5"
run "$BIN/fleet" check box1; is "$?" 5 "check box1: exit 5"

banner "(2) the probe"
run "$BIN/fleet-probe"; is "$?" 0 "fleet-probe, locally"
cp "$OUT" "$WORK/local.probe"
python3 -I -c '
import sys; sys.path.insert(0, sys.argv[1]); import probe
sections, complete = probe.parse(open(sys.argv[2]).read())
print("complete" if complete else "cut short")
print(",".join(n for n in probe.SECTIONS if n in sections))
f = probe.fields(sections, "HOST")
print(f.get("name", "") != "", f.get("probed", "")[:2])
print(probe.fields(sections, "OS").get("kernel", "") != "")' "$ROOT/lib" "$WORK/local.probe" > "$WORK/parsed"
is "$(sed -n 1p "$WORK/parsed")" "complete" "###END closes the probe"
is "$(sed -n 2p "$WORK/parsed")" "HOST,OS,HARDWARE,UPTIME,DISK,PORTS,SERVICES,JOBS" "every section parses"
is "$(sed -n 3p "$WORK/parsed")" "True 20" "HOST has a name and a probe time"
is "$(sed -n 4p "$WORK/parsed")" "True" "OS has a kernel"
is "$(tail -1 "$WORK/local.probe")" "###END" "the last line is ###END"
# the probe reads and never writes: inside probe(), no redirect to anything but /dev/null, and no command that changes a machine
sed -n '/^probe() {/,/^}/p' "$BIN/fleet-probe" | grep -v '^[[:space:]]*#' | sed -e 's|[0-9]*>[[:space:]]*/dev/null||g' -e 's/2>&1//g' -e 's/NR > 1//' -e 's/NF >= 9//' > "$WORK/probe-body"
if grep -qE '>' "$WORK/probe-body"; then bad "the probe redirects somewhere other than /dev/null: $(grep -E '>' "$WORK/probe-body" | head -3)"
else ok "the probe redirects nowhere but /dev/null"; fi
if grep -qE '(^|[ ;|(])(rm|mv|cp|tee|dd|chmod|chown|sudo|kill|touch|mkdir|launchctl (load|unload|bootstrap|bootout)|systemctl (start|stop|restart|enable|disable)) ' "$WORK/probe-body"; then
  bad "the probe runs a command that changes a machine"; else ok "the probe runs no command that changes a machine"; fi
# sh -s, as a far machine runs it
sh -s < "$BIN/fleet-probe" > "$WORK/sh-s.probe" 2> /dev/null; is "$?" 0 "sh -s < fleet-probe"
is "$(tail -1 "$WORK/sh-s.probe")" "###END" "the same probe over sh -s"

banner "(3) fleet add: FLEET.md, the record, the summary"
run "$BIN/fleet" add box1 --role "build box" --ssh box1-alias; is "$?" 0 "add box1"
has "machines/box1.md" "$OUT" "it names what it wrote"
has "Review:" "$OUT" "it prints what to review"
F="$CC_HOME/docs/FLEET.md"
has "A machine that is not listed here is out of scope" "$F" "FLEET.md is made from the template"
has '| `box1` ([record](../machines/box1.md)) | build box | `ssh box1-alias` |' "$F" "the row"
R="$CC_HOME/machines/box1.md"
has "host: box1" "$R" "the record's front matter"
has "role: build box" "$R" "its role"
has "kind: headless" "$R" "a remote machine is headless"
has "ssh: box1-alias" "$R" "its ssh alias"
if grep -qE '^probed: 20[0-9]{2}-[0-9]{2}-[0-9]{2}$' "$R" && grep -qE '^updated: 20[0-9]{2}-[0-9]{2}-[0-9]{2}$' "$R"; then ok "probed and updated are dated"; else bad "no probed/updated date"; fi
has "From the probe of 20" "$R" "each checked section says which day it came from"
case "$(record_state box1)" in "ok box1 "*"Listening ports"*) ok "contracts reads the record as ok, with a Listening ports section" ;; *) bad "record: $(record_state box1)" ;; esac
case "$(record_state box1)" in *"launchd jobs"* | *"systemd jobs"*) ok "and a jobs section" ;; *) bad "no jobs section: $(record_state box1)" ;; esac
S="$CC_STATE/summary/fleet.json"
is "$(jq -r '[.schema, .name, (.counts["reachable.box1"]), .counts.hosts] | tojson' "$S")" '["summary/1","fleet",1,1]' "summary/fleet.json: reachable.box1 is 1"
is "$(jq -r '.counts["drift.box1"]' "$S")" "-1" "drift is not checked yet, so -1, not 0"

banner "(4) nothing is written to a remote"
is "$(calls)" 1 "one ssh call for one add"
is "$(cat "$STUBDIR/args.1")" "-o BatchMode=yes -o ConnectTimeout=10 box1-alias sh -s" "its arguments: the alias, and sh -s"
if cmp -s "$STUBDIR/stdin.1" "$BIN/fleet-probe"; then ok "what was sent is exactly the probe script"; else bad "stdin differs from the probe script"; fi

banner "(5) add again keeps what is there"
printf '\nMy own note.\n' >> "$R"
cp "$R" "$WORK/record.before"
cp "$F" "$WORK/fleet.before"
run "$BIN/fleet" add box1 --role "something else"; is "$?" 0 "add box1 again"
if cmp -s "$R" "$WORK/record.before"; then ok "the record is untouched: one writer"; else bad "the record changed"; fi
if cmp -s "$F" "$WORK/fleet.before"; then ok "FLEET.md has no second row"; else bad "FLEET.md changed"; fi
has "NOT touched" "$OUT" "it says so"
run "$BIN/fleet" add box9 --role x --ssh down-box; is "$?" 75 "a host that cannot be reached: exit 75"
has "box9" "$ERR" "it names the host"
[ ! -e "$CC_HOME/machines/box9.md" ] && ok "no record for a host that did not answer" || bad "a record was written"
lacks "box9" "$F" "no row for it either"
run "$BIN/fleet" add box1 --role x --dry-run; is "$?" 0 "--dry-run"
has "would be" "$OUT" "--dry-run says what it would do"

banner "(6) fleet list"
printf '| `box2` ([record](../machines/box2.md)) | a nas | `ssh box2` |\n' >> "$F"
run "$BIN/fleet" list --json; is "$?" 0 "list --json"
is "$(jq -r '.hosts | map(.host + ":" + .reachable + ":" + .record) | join(",")' "$OUT")" "box1:yes:ok,box2:not checked:missing" "reachable yes, and not checked for a host nobody probed; box2 has no record"
is "$(jq -r '.hosts[0] | [.role, .ssh, .local, .record_age_days] | tojson' "$OUT")" '["build box","box1-alias",false,0]' "role, ssh alias, local, record age"
is "$(jq -r '.hosts[1].probed' "$OUT")" "null" "box2 was never probed"
run "$BIN/fleet" list; is "$?" 0 "list"
has "box1" "$OUT" "the table names box1"
has "not checked" "$OUT" "and says not checked"

banner "(7) fleet check"
n0="$(calls)"
run "$BIN/fleet" check box1; is "$?" 0 "check box1: no drift"
has "no drift in launchd, ports" "$OUT" "it says what it checked"
has "not checked: brew" "$OUT" "and what it could not"
is "$(( $(calls) - n0 ))" 1 "one probe"
is "$(jq -r '.counts["drift.box1"]' "$S")" "0" "the summary: drift 0"
run "$BIN/fleet" list --json
is "$(jq -r '.hosts[0].drift' "$OUT")" "0" "list sees the drift count"
# a port in the record that is not listening, and one listening that is not in the record
sed -i.bak 's/^## Listening ports (checked)$/## Listening ports (checked)\n\n- `64999` — a ghost/' "$R"
run "$BIN/fleet" check box1; is "$?" 1 "check box1: drift is exit 1"
has "missing: 64999" "$OUT" "a recorded port nobody listens on"
is "$(jq -r '.counts["drift.box1"]' "$S")" "1" "the summary: drift 1"
run "$BIN/fleet" check box1 --json
is "$(jq -r '.[0] | [.host, .reachable, .drift] | tojson' "$OUT")" '["box1","yes",1]' "check --json"
printf '| `box3` ([record](../machines/box3.md)) | gone | `ssh down-box` |\n' >> "$F"
run "$BIN/fleet" check box3; is "$?" 75 "check a host that cannot be reached: exit 75"
has "reachable no" "$OUT" "it says no"
is "$(jq -r '[.counts["reachable.box3"], .counts.unreachable] | tojson' "$S")" "[0,1]" "the summary: unreachable"
is "$(jq -r '.errors | length' "$S")" "1" "and it is an error line"
run "$BIN/fleet" check box2; is "$?" 1 "check a host with no record: exit 1"
has "not checked: no record" "$OUT" "it says not checked, not ok"
is "$(jq -r '.counts["reachable.box1"]' "$S")" "1" "the summary keeps what it knew of box1"
run "$BIN/fleet" list --json
is "$(jq -r '.hosts | map(.reachable) | join(",")' "$OUT")" "yes,yes,no" "list after the checks"

banner "(8) an unknown host"
n0="$(calls)"
run "$BIN/fleet" check nobody; is "$?" 5 "check nobody: exit 5"
has "out of scope" "$ERR" "it says out of scope"
is "$(calls)" "$n0" "and ssh was not called"

banner "(9) a Linux box, and a probe from a hostile machine"
# gen_probe <file> <the PORTS section's lines, printf-formatted>: a canned Linux probe, with real tabs
gen_probe() {
  {
    printf 'Last login: never\n###HOST\nname: pi\nprobed: 2026-12-01T09:00:00Z\n###OS\nkernel: Linux 6.1.0 aarch64\nname: Debian GNU/Linux 12 (bookworm)\n'
    printf '###HARDWARE\nmodel: Raspberry Pi 5\ncpu: Cortex-A76\ncores: 4\nmemory: 8 GB\n###UPTIME\n09:00:00 up 3 days\n'
    printf '###DISK\nFilesystem Size Used Avail Use%% Mounted on\n/dev/root 58G 12G 44G 22%% /\n###PORTS\n'
    printf "$2"
    printf '###SERVICES\nssh.service\n###JOBS\nbackup.timer\n###END\n'
  } > "$1"
}
gen_probe "$WORK/linux.probe" '22\tsshd\n8080\tnginx`; rm -rf ~ #\n'
export STUB_CANNED="$WORK/linux.probe"
run "$BIN/fleet" add pi --role "media box" --ssh pi; is "$?" 0 "add pi from a canned Linux probe"
P="$CC_HOME/machines/pi.md"
has "## systemd jobs (checked)" "$P" "a Linux box records systemd jobs"
has '- `backup.timer`' "$P" "its timer"
has '- `22` — sshd' "$P" "its ports"
lacks '`; rm' "$P" "a backtick from the probe never reaches the record"
has "os: Debian GNU/Linux 12 (bookworm)" "$P" "the OS from the probe"
has "probed: 2026-12-01" "$P" "dated with the probe's own time"
has "Raspberry Pi 5" "$P" "the hardware"
case "$(record_state pi)" in "ok pi Listening ports|systemd jobs") ok "contracts: ok, with systemd jobs and Listening ports" ;; *) bad "record: $(record_state pi)" ;; esac
run "$BIN/fleet" check pi; is "$?" 0 "check pi: no drift"
gen_probe "$WORK/linux2.probe" '22\tsshd\n8080\tnginx`; rm -rf ~ #\n9999\tnewcomer\n'
STUB_CANNED="$WORK/linux2.probe" run "$BIN/fleet" check pi; is "$?" 1 "a new listener is drift"
has "unrecorded: 9999" "$OUT" "unrecorded: 9999 (newcomer)"
gen_probe "$WORK/linux3.probe" '# not checked: neither lsof nor ss is installed\n'
STUB_CANNED="$WORK/linux3.probe" run "$BIN/fleet" check pi; is "$?" 1 "a section the probe could not take is not a pass"
has "could not be checked" "$OUT" "ports: could not be checked"
is "$(jq -r '.counts["drift.pi"]' "$S")" "-1" "the summary: drift unknown, not 0"
printf '###HOST\nname: pi\n' > "$WORK/cut.probe"
STUB_CANNED="$WORK/cut.probe" run "$BIN/fleet" check pi; is "$?" 1 "a probe cut short is not a pass"
unset STUB_CANNED

banner "(10) this Mac needs no ssh"
n0="$(calls)"
printf -- '---\nhost: %s\nrole: workstation\n---\n# me\n' "$HOSTNAME_ME" > "$CC_HOME/machines/$HOSTNAME_ME.md"
rm -f "$F"
run "$BIN/fleet" add "$HOSTNAME_ME" --role workstation; is "$?" 0 "add this Mac"
has "You are on it" "$F" "its row says you are on it"
is "$(calls)" "$n0" "no ssh call"
run "$BIN/fleet" check "$HOSTNAME_ME" --json
case "$?" in 0 | 1) ok "check this Mac: it ran (what this machine listens on is its own)" ;; *) bad "check this Mac: exit $?" ;; esac
is "$(jq -r '.[0].reachable' "$OUT")" "yes" "reachable yes"
is "$(calls)" "$n0" "still no ssh call"

banner "(11) map-check --probe"
run map-check --host box1 --probe "$WORK/local.probe" --only brew; is "$?" 0 "only a section a probe cannot take: no drift, and it says not checked"
has "not checked" "$OUT" "map-check: not checked"
run map-check --host box1 --probe "$WORK/cut.probe"; is "$?" 2 "an incomplete probe: exit 2"
run map-check --host box1 --probe "$WORK/none.probe"; is "$?" 2 "a probe file that is not there: exit 2"
run map-check --host nobody --probe "$WORK/local.probe"; is "$?" 5 "no record: exit 5"
rm -f "$CC_STATE/summary/map-check.json"
map-check --host "$HOSTNAME_ME" --probe "$WORK/local.probe" > /dev/null 2>&1
[ ! -e "$CC_STATE/summary/map-check.json" ] && ok "a probe run writes no map-check summary" || bad "a probe run wrote the summary"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
