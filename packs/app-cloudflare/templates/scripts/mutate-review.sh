#!/usr/bin/env bash
# mutate-review.sh — mutation review of the lines a change touches in the project's core paths (docs/TESTING.md,
# "Strength"). Coverage says a line ran; this says whether a test would notice it changing.
#
# Usage: scripts/mutate-review.sh [BASE]        (`just mutate-review [BASE]`)
#   BASE defaults to the merge-base of HEAD with origin/main. The files that changed between BASE and the working tree
#   (commits and edits not committed yet; a new file once it is `git add`ed) are kept when they match CORE_PATHS in
#   .github/ci/config: shell globs, space separated, sign-in, scoping, keys and payments. No CORE_PATHS, or no core file
#   changed: it says so and exits 0. Tests, *.d.ts and files that are not TypeScript or JavaScript are never mutated.
#
# The new-side line ranges of `git diff -U0 BASE` become Stryker's `--mutate 'src/x.ts:12-40,…'`, so only the changed
# lines are mutated; it runs with --incremental and --concurrency 4, the vitest runner and vitest.mutate.config.ts
# (the normal vitest config with isolate: true: Stryker's per-test coverage loses mutants when modules are shared across
# files). The JSON report (reports/mutation/mutation.json) is read back and printed:
#     file:line mutator original → replacement       one per survivor, a change no test noticed
#         covered by: <test names>
#     not covered (…)                                 code no test reaches, listed apart
#     a count
# A NoCoverage mutant on a line that other mutants covered cannot be a gap in the tests: it is a fault in the run (the
# coverage was lost, usually by shared modules). It is reported as one and the exit is non-zero, so no test is written for it.
# Read every survivor: a new test derived from the spec, or `// Stryker disable next-line <mutator>: <reason>` for an
# equivalent mutant, approved by the main session and never by the agent that wrote the code.
#
# Run it by hand before merging a change to a core path. Never on every push: with real bindings it takes minutes a file.
#
# Exit codes: 0 every mutant was killed, or nothing to review · 1 a mutant survived or was not covered, or the run itself
# failed or lost coverage · 2 usage · 3 pnpm or Stryker is missing · 5 no stryker.config.json or vitest.mutate.config.ts
set -euo pipefail
# The project's root is the folder above scripts/, wherever this is run from; ci-lib.sh is the project's own copy.
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
. "$root/.github/ci/ci-lib.sh"

say() { echo "mutate-review: $*" >&2; }
usage() { echo "usage: scripts/mutate-review.sh [BASE]" >&2; exit "$EX_USAGE"; }
case "${1:-}" in -h | --help) sed -n '2,/^set -/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0 ;; esac
[ $# -le 1 ] || usage
case "${1:-}" in -*) usage ;; esac

cd "$root"
ci_load_config

if [ -z "${CORE_PATHS// /}" ]; then
  echo "mutate-review: no CORE_PATHS in .github/ci/config: nothing to review (list the sign-in, scope, key and payment paths there)"
  exit 0
fi

base="${1:-}"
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

command -v pnpm > /dev/null || { say "pnpm is not installed"; exit "$EX_DEPS"; }
command -v node > /dev/null || { say "node is not installed"; exit "$EX_DEPS"; }
if ! pnpm exec stryker --version > /dev/null 2>&1; then
  say "StrykerJS is not installed here: run pnpm install, or pnpm add -D @stryker-mutator/core @stryker-mutator/vitest-runner"
  exit "$EX_DEPS"
fi
for f in stryker.config.json vitest.mutate.config.ts; do
  [ -f "$f" ] || { say "no $f here: the app templates have one"; exit "$EX_CONFIG"; }
done

report=reports/mutation/mutation.json
rm -f "$report"
say "mutating $(printf '%s\n' "$ranges" | wc -l | tr -d ' ') range(s) in $nfiles file(s) since $short"
rc_run=0
pnpm exec stryker run --mutate "$mutate" --incremental --concurrency 4 >&2 || rc_run=$?
if [ ! -f "$report" ]; then
  say "stryker exited $rc_run and wrote no $report: the run failed (Stryker's output above says why; a test that fails in its first run is the usual reason)"
  exit "$EX_FAIL"
fi

REPORT="$report" exec node --input-type=module - << 'JS'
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
process.exit(survived.length + gaps.length + lost.length > 0 ? 1 : 0);
JS
