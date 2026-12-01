#!/usr/bin/env bash
# mutate-review.sh — mutation review of the lines a change touches in the project's core paths (docs/TESTING.md,
# "Strength"). Coverage says a line ran; this says whether a test would notice it changing.
#
# Usage: scripts/mutate-review.sh [--full] [--anyway] [BASE]        (`just mutate-review [--full] [--anyway] [BASE]`)
#   The repo's stage decides whether it runs (docs/STAGES.md): STAGE= in .github/ci/config, else the repo's GitHub topic
#   stage-<name>, else pilot, so a repo with no stage yet is never skipped by accident. prototype, internal, hobby: off
#   (it says so and exits 0) · pilot, production: core (a survivor blocks the merge). MUTATE_AT_<STAGE>=off|advisory|core
#   in .github/ci/config changes one stage; advisory runs the review and never blocks. --anyway runs an off stage as
#   advisory. An unknown stage or policy exits 5.
#   Whole-suite (static) mutants, the ones only a module's loading runs, re-run every test each and once made a run 43
#   minutes long: Stryker skips them (--ignoreStatic) unless --full is given. Run --full before a production release.
#   BASE defaults to the merge-base of HEAD with origin/main. The files that changed between BASE and the working tree
#   (commits and edits not committed yet; a new file once it is `git add`ed) are kept when they match CORE_PATHS in
#   .github/ci/config: shell globs, space separated, sign-in, scoping, keys and payments. No CORE_PATHS, or no core file
#   changed: it says so and exits 0. Tests, *.d.ts and files that are not TypeScript or JavaScript are never mutated.
#
# The new-side line ranges of `git diff -U0 BASE` become Stryker's `--mutate 'src/x.ts:12-40,…'`, so only the changed
# lines are mutated; it runs with --incremental, the vitest runner and vitest.mutate.config.ts (the normal vitest config
# with isolate: true, since Stryker's per-test coverage loses mutants when modules are shared across files; maxWorkers: 2;
# and TEST_ISOLATED, which makes test/setup.ts stop each file's miniflare). The JSON report (reports/mutation/mutation.json)
# is read back and printed:
#     file:line mutator original → replacement       one per survivor, a change no test noticed
#         covered by: <test names>
#     not covered (…)                                 code no test reaches, listed apart
#     a count
# A NoCoverage mutant on a line that other mutants covered cannot be a gap in the tests: it is a fault in the run (the
# coverage was lost, usually by shared modules). It is reported as one and the exit is non-zero, so no test is written for it.
# Read every survivor: a new test derived from the spec, or `// Stryker disable next-line <mutator>: <reason>` for an
# equivalent mutant, approved by the main session and never by the agent that wrote the code.
#
# Safe on a small Mac. A run once leaked a workerd per test file, a retry doubled them, and 556 workerd took a 16 GB Mac
# down. So:
#   one run per machine: a lock in $CC_STATE (default ~/.local/state/claude-computer)/mutate.lock; another live run
#     means exit 1 (wait for it; never kill it to start another), a dead one's lock is taken over;
#   concurrency: MUTATE_CONCURRENCY, else one Stryker runner per 24 GB of memory, 1 to 4 (a 16 GB Mac gets 1);
#   preflight: it refuses to start past MUTATE_MAX_WORKERD (50) orphaned workerd on the machine (parent gone; a dev
#     server or another project's tests has a parent and never counts), or at critical memory pressure;
#   watchdog: every 2 s it counts this run's own workerd (working folder under .stryker-tmp/) and stops the run past
#     MUTATE_MAX_WORKERD; it warns at the start when test/support.ts caches a miniflare and has no disposeShared;
#   cleanup: Stryker runs in its own process group; however the script ends (done, Ctrl-C, TERM) the group is stopped,
#     TERM then KILL, and any workerd left under .stryker-tmp/ is killed, never one in the app folder itself.
# Run it by hand, from the main session, once, before merging a change to a core path; never on every push. A run can take
# most of an hour: start it in the background and wait for it, never under `timeout`, never killed and started again.
#
# Exit codes: 0 every mutant was killed, nothing to review, the stage's review is off, or advisory · 1 a mutant survived or
# was not covered, the run failed or lost coverage, another run holds the lock, or the machine is not fit to start ·
# 2 usage · 3 pnpm or Stryker is missing · 5 no stryker.config.json or vitest.mutate.config.ts, or an unknown stage
set -euo pipefail
# The project's root is the folder above scripts/, wherever this is run from; ci-lib.sh is the project's own copy.
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
. "$root/.github/ci/ci-lib.sh"

say() { echo "mutate-review: $*" >&2; }
usage() { echo "usage: scripts/mutate-review.sh [--full] [--anyway] [BASE]" >&2; exit "$EX_USAGE"; }
full="" anyway="" base=""
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help) sed -n '2,/^set -/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0 ;;
    --full) full=1 ;;
    --anyway) anyway=1 ;;
    -*) usage ;;
    *) [ -z "$base" ] || usage; base="$1" ;;
  esac
  shift
done

cd "$root"
ci_load_config


if [ -z "${CORE_PATHS// /}" ]; then
  echo "mutate-review: no CORE_PATHS in .github/ci/config: nothing to review (list the sign-in, scope, key and payment paths there)"
  exit 0
fi

if [ -z "$base" ]; then
  base="$(git merge-base HEAD origin/main 2> /dev/null || true)"
  [ -n "$base" ] || { say "no origin/main to take the merge-base with: pass BASE"; exit "$EX_USAGE"; }
fi
git rev-parse --verify -q "$base^{commit}" > /dev/null || { say "$base is not a commit"; exit "$EX_USAGE"; }
short="$(git rev-parse --short "$base")"

# A file to mutate: in the core paths, TypeScript or JavaScript, and not a test or a declaration file.
mutable() {
  ci_matches "$1" "$CORE_PATHS" || return 1
  case "$1" in
    *.d.ts | *.test.* | *.spec.*) return 1 ;;
    *.ts | *.tsx | *.mts | *.cts | *.js | *.jsx | *.mjs | *.cjs) return 0 ;;
  esac
  return 1
}

nfiles=0
while IFS= read -r f; do
  [ -n "$f" ] || continue
  mutable "$f" && nfiles=$((nfiles + 1))
done < <(git diff --name-only --no-renames --relative --diff-filter=ACMR "$base" --)

if [ "$nfiles" -eq 0 ]; then
  echo "mutate-review: no core paths changed since $short: nothing to review"
  exit 0
fi

# file:start-end for every hunk that has added or changed lines; a pure deletion has none to mutate.
ranges=""
while IFS= read -r r; do
  [ -n "$r" ] || continue
  mutable "${r%%:*}" || continue
  ranges="$ranges$r"$'\n'
done < <(git diff -U0 --no-color --no-renames --relative "$base" -- | awk '
  /^\+\+\+ / { file = ($2 == "/dev/null") ? "" : substr($0, 7); next }
  /^@@ / && file != "" {
    plus = $3; sub(/^\+/, "", plus)
    n = split(plus, p, ",")
    start = p[1]; count = (n > 1) ? p[2] : 1
    if (count > 0) printf "%s:%d-%d\n", file, start, start + count - 1
  }')
ranges="${ranges%$'\n'}"
if [ -z "$ranges" ]; then
  echo "mutate-review: the core changes since $short only delete lines: nothing to mutate"
  exit 0
fi
mutate="$(printf '%s\n' "$ranges" | paste -sd, -)"

# ---- The stage and its policy (docs/STAGES.md) ------------------------------------------------------------------------
# STAGE and MUTATE_AT_<STAGE> are read from .github/ci/config, which ci_load_config has sourced. MUTATE_GH stubs gh.
# Asked only once there is something to review, so a change with nothing to mutate never reaches the network.
stage="${STAGE:-}" stage_from="STAGE in .github/ci/config"
if [ -z "$stage" ]; then
  stage="$("${MUTATE_GH:-gh}" repo view --json repositoryTopics -q '.repositoryTopics[].name' 2> /dev/null | sed -n 's/^stage-//p' | head -1 || true)"
  stage_from="the GitHub topic stage-$stage"
fi
[ -n "$stage" ] || { stage=pilot; stage_from="no stage yet, so pilot: \`stage apply\` sets one"; }
case "$stage" in
  prototype | internal | hobby) policy=off ;;
  pilot | production) policy=core ;;
  *) say "unknown stage '$stage' ($stage_from): prototype, internal, hobby, pilot or production"; exit "$EX_CONFIG" ;;
esac
override_var="MUTATE_AT_$(printf '%s' "$stage" | tr '[:lower:]' '[:upper:]')"
[ -z "${!override_var:-}" ] || policy="${!override_var}"
case "$policy" in
  off | advisory | core) ;;
  *) say "$override_var must be off, advisory or core: got '$policy'"; exit "$EX_CONFIG" ;;
esac
if [ "$policy" = off ]; then
  if [ -z "$anyway" ]; then
    echo "mutate-review: stage $stage ($stage_from): mutation review is off. --anyway runs it as advisory; $override_var=core in .github/ci/config turns it on"
    exit 0
  fi
  policy=advisory
fi
say "stage $stage ($stage_from): $policy$([ -z "$full" ] || echo ', whole-suite mutants included')"
[ "$stage" != production ] || [ -n "$full" ] || say "production: run with --full before a release"

command -v pnpm > /dev/null || { say "pnpm is not installed"; exit "$EX_DEPS"; }
command -v node > /dev/null || { say "node is not installed"; exit "$EX_DEPS"; }
if ! pnpm exec stryker --version > /dev/null 2>&1; then
  say "StrykerJS is not installed here: run pnpm install, or pnpm add -D @stryker-mutator/core @stryker-mutator/vitest-runner"
  exit "$EX_DEPS"
fi
for f in stryker.config.json vitest.mutate.config.ts; do
  [ -f "$f" ] || { say "no $f here: the app templates have one"; exit "$EX_CONFIG"; }
done

# ---- One run per machine, watched, and cleaned up however it ends ---------------------------------------------------
lock_dir="${CC_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/claude-computer}/mutate.lock"
max_workerd="${MUTATE_MAX_WORKERD:-50}"
case "$max_workerd" in '' | *[!0-9]*) say "MUTATE_MAX_WORKERD must be a whole number: got '$max_workerd'"; exit "$EX_USAGE" ;; esac
run_pid="" have_lock=""

# The pids of workerd whose working folder is under this project's .stryker-tmp/ (never a dev server in the project itself).
sandbox_workerd() {
  local sandbox="$PWD/.stryker-tmp/" p d
  for p in $(pgrep -x workerd 2> /dev/null || true); do
    if [ -d /proc/self ]; then
      d="$(readlink "/proc/$p/cwd" 2> /dev/null)" || continue
    else
      d="$(lsof -a -d cwd -p "$p" -Fn 2> /dev/null | sed -n 's/^n//p')" || continue
    fi
    case "$d/" in "$sandbox"*) echo "$p" ;; esac
  done
}

kill_sandbox_workerd() {
  local left
  left="$(sandbox_workerd)"
  [ -n "$left" ] || return 0
  say "stopping $(printf '%s\n' "$left" | wc -l | tr -d ' ') workerd left in .stryker-tmp"
  # shellcheck disable=SC2086 # one pid per word
  kill -KILL $left 2> /dev/null || true
}

# shellcheck disable=SC2329 # run by the EXIT trap
cleanup() {
  local code=$?
  trap - EXIT INT TERM
  if [ -n "$run_pid" ]; then
    if kill -TERM -- "-$run_pid" 2> /dev/null; then sleep 1; fi
    kill -KILL -- "-$run_pid" 2> /dev/null || true
  fi
  if [ -n "$have_lock" ]; then
    kill_sandbox_workerd
    rm -rf "$lock_dir"
  fi
  exit "$code"
}

mkdir -p "$(dirname "$lock_dir")"
if ! mkdir "$lock_dir" 2> /dev/null; then
  holder="$(cat "$lock_dir/pid" 2> /dev/null || true)"
  if [ -n "$holder" ] && kill -0 "$holder" 2> /dev/null; then
    say "another mutation run is using this machine (pid $holder, in $(cat "$lock_dir/where" 2> /dev/null || echo '?'))."
    say "Wait for it to finish and run again; never kill it to start another."
    exit "$EX_FAIL"
  fi
  say "taking over the lock of a run that is gone (pid ${holder:-?})"
  rm -rf "$lock_dir"
  mkdir "$lock_dir"
fi
have_lock=1
echo $$ > "$lock_dir/pid"
echo "$PWD" > "$lock_dir/where"
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

kill_sandbox_workerd # a run of this project killed before it could clean up
orphans="$(pgrep -P 1 -x workerd 2> /dev/null | wc -l | tr -d ' ')"
if [ "$orphans" -gt "$max_workerd" ]; then
  say "$orphans orphaned workerd are running on this machine (more than $max_workerd): a run that was killed left them."
  say "See them with \`pgrep -lP 1 -x workerd\` and stop them before mutating."
  exit "$EX_FAIL"
fi
if [ "$(sysctl -n kern.memorystatus_vm_pressure_level 2> /dev/null || echo 1)" = 4 ]; then
  say "memory pressure is critical on this machine: not starting. Close something and run again."
  exit "$EX_FAIL"
fi
if [ -f test/support.ts ] && grep -q 'shared ??=' test/support.ts && ! grep -q 'disposeShared' test/support.ts; then
  say "warning: test/support.ts keeps a miniflare per module and never stops it, so the isolated run leaks one workerd per"
  say "test file (the watchdog stops it past $max_workerd). Copy disposeShared (test/support.ts), the TEST_ISOLATED afterAll"
  say "(test/setup.ts) and env: { TEST_ISOLATED: \"1\" } (vitest.mutate.config.ts) from the app-cloudflare scaffolds."
fi

concurrency="${MUTATE_CONCURRENCY:-}"
if [ -n "$concurrency" ]; then
  case "$concurrency" in *[!0-9]* | 0*) say "MUTATE_CONCURRENCY must be a whole number from 1: got '$concurrency'"; exit "$EX_USAGE" ;; esac
else
  mem="$(sysctl -n hw.memsize 2> /dev/null || awk '/^MemTotal:/ { printf "%d", $2 * 1024 }' /proc/meminfo 2> /dev/null || echo 0)"
  case "$mem" in '' | *[!0-9]*) mem=0 ;; esac
  concurrency=$((mem / 25769803776)) # 24 GB
  [ "$concurrency" -ge 1 ] || concurrency=1
  [ "$concurrency" -le 4 ] || concurrency=4
fi

static=(--ignoreStatic)
[ -z "$full" ] || static=()
report=reports/mutation/mutation.json
rm -f "$report"
say "mutating $(printf '%s\n' "$ranges" | wc -l | tr -d ' ') range(s) in $nfiles file(s) since $short, concurrency $concurrency"
rc_run=0
# Its own process group (set -m), so cleanup stops Stryker, its vitest workers and every workerd under them together.
# </dev/null: a background job that reads the terminal would stop.
set -m
pnpm exec stryker run --mutate "$mutate" --incremental --concurrency "$concurrency" ${static[@]+"${static[@]}"} < /dev/null >&2 &
run_pid=$!
set +m
while kill -0 "$run_pid" 2> /dev/null; do
  count="$(sandbox_workerd | wc -l | tr -d ' ')"
  if [ "$count" -gt "$max_workerd" ]; then
    say "$count workerd are running in this run (more than $max_workerd): stopping it. The tests start a miniflare per file"
    say "and never stop it: add disposeShared and the TEST_ISOLATED afterAll from the app-cloudflare scaffolds' test/."
    exit "$EX_FAIL"
  fi
  sleep 2 &
  wait $! || true
done
wait "$run_pid" || rc_run=$?
# run_pid stays set: whatever Stryker left running in its group is stopped by cleanup when the script ends.
if [ ! -f "$report" ]; then
  say "stryker exited $rc_run and wrote no $report: the run failed (Stryker's output above says why; a test that fails in its first run is the usual reason)"
  exit "$EX_FAIL"
fi

rc=0
ADVISORY="$([ "$policy" = advisory ] && echo 1 || true)" REPORT="$report" node --input-type=module - << 'JS' || rc=$?
import { readFileSync } from "node:fs";

const report = JSON.parse(readFileSync(process.env.REPORT, "utf8"));
const tests = new Map();
for (const [file, entry] of Object.entries(report.testFiles ?? {})) {
  for (const t of entry.tests ?? []) tests.set(t.id, t.name || file);
}
const flat = (s) => s.replace(/\s+/g, " ").trim();
const clip = (s) => (s.length > 80 ? `${s.slice(0, 77)}...` : s);
// The original text: the source from the mutant's start to its end (lines and columns are 1-based, the end exclusive).
function original(source, { start, end }) {
  const lines = source.split("\n");
  if (start.line === end.line) return lines[start.line - 1].slice(start.column - 1, end.column - 1);
  const middle = lines.slice(start.line, end.line - 1);
  return [lines[start.line - 1].slice(start.column - 1), ...middle, lines[end.line - 1].slice(0, end.column - 1)].join("\n");
}

const all = [];
const counts = {};
for (const [file, entry] of Object.entries(report.files ?? {})) {
  for (const m of entry.mutants ?? []) {
    counts[m.status] = (counts[m.status] ?? 0) + 1;
    all.push({
      file,
      line: m.location.start.line,
      status: m.status,
      text: `${file}:${m.location.start.line} ${m.mutatorName} ${clip(flat(original(entry.source ?? "", m.location)))} → ${clip(flat(m.replacement ?? ""))}`,
      by: [...new Set((m.coveredBy ?? []).map((id) => tests.get(id) ?? id))],
    });
  }
}
// A line some mutant was run on was reached by a test; a NoCoverage mutant on it was lost by the run.
const reached = new Set(all.filter((m) => ["Killed", "Survived", "Timeout"].includes(m.status)).map((m) => `${m.file}:${m.line}`));
const order = (a, b) => (a.file === b.file ? a.line - b.line : a.file < b.file ? -1 : 1);
const survived = all.filter((m) => m.status === "Survived").sort(order);
const noCoverage = all.filter((m) => m.status === "NoCoverage");
const lost = noCoverage.filter((m) => reached.has(`${m.file}:${m.line}`)).sort(order);
const gaps = noCoverage.filter((m) => !reached.has(`${m.file}:${m.line}`)).sort(order);

if (survived.length > 0) console.log("survived (no test noticed the change):");
for (const m of survived) {
  console.log(m.text);
  const shown = m.by.slice(0, 5).join("; ");
  console.log(`    covered by: ${shown || "(no test names in the report)"}${m.by.length > 5 ? ` (+${m.by.length - 5} more)` : ""}`);
}
if (gaps.length > 0) {
  console.log("not covered (no test reaches this code; derive the tests from the spec, not from the code):");
  for (const m of gaps) console.log(m.text);
}
const total = Object.values(counts).reduce((a, b) => a + b, 0);
const plural = (n, one, many) => (n === 1 ? one : many);
console.log(
  `mutate-review: ${total} ${plural(total, "mutant", "mutants")}: ${counts.Killed ?? 0} killed, ${counts.Timeout ?? 0} timed out, ${survived.length} survived, ${gaps.length} not covered${lost.length > 0 ? `, ${lost.length} lost` : ""}`,
);
if (lost.length > 0) {
  const where = [...new Set(lost.map((m) => `${m.file}:${m.line}`))].join(", ");
  console.error(
    `mutate-review: the run lost coverage: ${lost.length} ${plural(lost.length, "mutant is", "mutants are")} NoCoverage on a line that other mutants covered (${where}). That is a fault in the run, not a gap in the tests: check that vitest.mutate.config.ts runs with isolate: true, and run again.`,
  );
}
// Advisory: survivors and gaps are printed and do not block; a run that lost coverage still fails, it proves nothing.
const blocking = (process.env.ADVISORY ? 0 : survived.length + gaps.length) + lost.length;
if (process.env.ADVISORY && survived.length + gaps.length > 0)
  console.log("mutate-review: advisory at this stage: read the survivors above; they do not block");
process.exit(blocking > 0 ? 1 : 0);
JS
exit "$rc"
