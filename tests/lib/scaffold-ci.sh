# tests/lib/scaffold-ci.sh — what the CI files of every scaffold must look like (docs/CI.md). Sourced by the tests
# of new-app's targets (tests/new-app.sh, packs/app-cloudflare/tests, packs/app-native/tests); it is not a test and
# `tests/*.sh` does not list it.
#
# The caller provides ROOT (the product), `ok` and `bad` (one line each, counting), and HAVE_RUBY and HAVE_JUST
# (1 when ruby and just are installed). Then:
#
#   scaffold_ci <scaffold dir> <cli|web|ssr|site|mobile|desktop>
#
# Checks, for the scaffold: the files and their copies of lib/ci/ · the config (CC_CI, CI_SKIP, CI_KEEP) · the
# workflow is one job with the shape docs/CI.md asks for · the workflow's `paths` filter and the config say the same
# about a table of sample paths (GitHub's filter rules: the last matching pattern wins) · dependabot.yml · the
# justfile's `pre-push` recipe and `setup` turning the hook on.
#
# bash 3.2: no arrays, no mapfile.
# shellcheck shell=bash

# sci_is <got> <want> <what>
sci_is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }

# The workflow, as Ruby reads it: prints ok, or why not. ARGV[0] is the workflow.
SCI_WORKFLOW_RB='
require "yaml"
d = YAML.load_file(ARGV[0])
on = d[true] || d["on"] or abort "no triggers"
abort "triggers are #{on.keys.sort}" unless on.keys.sort == %w[pull_request push workflow_dispatch]
abort "push is not main only" unless on["push"]["branches"] == ["main"]
abort "name is not ci" unless d["name"] == "ci"
abort "permissions are #{d["permissions"]}" unless d["permissions"] == { "contents" => "read", "actions" => "read" }
c = d["concurrency"] or abort "no concurrency"
abort "the group has no sha for main" unless c["group"].to_s.include?("github.sha")
abort "cancel-in-progress is #{c["cancel-in-progress"]}" unless c["cancel-in-progress"].to_s.include?("!= ")
jobs = d["jobs"] or abort "no jobs"
abort "jobs are #{jobs.keys}" unless jobs.keys == ["check"]
j = jobs["check"]
abort "timeout is #{j["timeout-minutes"]}, want #{ARGV[1] || 10}" unless j["timeout-minutes"] == (ARGV[1] || 10).to_i
abort "the job waits for something" if j.key?("needs") || j.key?("if")
steps = j["steps"]
abort "the first step is not checkout" unless steps[0]["uses"].to_s.start_with?("actions/checkout@")
abort "checkout is not fetch-depth 0" unless steps[0]["with"] && steps[0]["with"]["fetch-depth"] == 0
abort "the second step is not the test-change check" unless steps[1]["run"].to_s.include?(".github/ci/test-change.sh")
abort "no Markdown step" unless steps.any? { |s| s["run"].to_s.include?("prettier") && s["run"].to_s.include?("--check") }
abort "a step is gated on a job output" if steps.any? { |s| s["if"].to_s.include?("needs.") }
puts "ok"
'

# The paths filter against sample paths. ARGV: the workflow, then path=code|content pairs (what ci-lib.sh says).
# Prints ok, or the first disagreement. GitHub tries the patterns in order, a `!` pattern removes, a later
# positive one puts back, and `**/` is zero or more folders.
SCI_PATHS_RB='
require "yaml"
d = YAML.load_file(ARGV[0])
on = d[true] || d["on"]
push, pr = on["push"]["paths"], on["pull_request"]["paths"]
abort "push and pull_request filters differ" unless push == pr
abort "no filter" if push.nil? || push.empty?
def re(g)
  s = Regexp.escape(g).gsub("\\*\\*/", "(?:.*/)?").gsub("\\*\\*", ".*").gsub("\\*", "[^/]*")
  Regexp.new("\\A#{s}\\z")
end
def runs?(paths, f)
  inc = false
  paths.each { |p| neg = p.start_with?("!"); inc = !neg if f.match?(re(neg ? p[1..] : p)) }
  inc
end
ARGV[1..].each do |pair|
  f, want = pair.split("=", 2)
  got = runs?(push, f) ? "code" : "content"
  abort "#{f}: the workflow says #{got}, the config says #{want}" unless got == want
end
puts "ok"
'

# The dependabot file: one line of JSON with what matters.
SCI_DEPENDABOT_RB='
require "yaml"
require "json"
d = YAML.load_file(ARGV[0])
out = d["updates"].map do |u|
  [u["package-ecosystem"], u["directory"], u["schedule"]["interval"], u["cooldown"]["default-days"],
   u["commit-message"]["prefix"],
   u["groups"].map { |k, g| [k, g["applies-to"], g["update-types"]] },
   (u["ignore"] || []).map { |i| i["dependency-name"] }]
end
puts JSON.generate([d["version"], out])
'

scaffold_ci() {
  local d="$1" stack="$2" f cc skip keep want p got t pairs said
  local ci="$d/.github/workflows/ci.yml"

  for f in .github/workflows/ci.yml .github/ci/config .github/ci/ci-lib.sh .github/ci/test-change.sh \
    .githooks/pre-push .githooks/pre-commit .github/dependabot.yml; do
    if [ -e "$d/$f" ]; then ok "has $f"; else bad "missing $f"; fi
  done
  for f in ci-lib.sh test-change.sh; do
    if cmp -s "$d/.github/ci/$f" "$ROOT/lib/ci/$f"; then ok "$f is identical to lib/ci/"; else bad "$f differs from lib/ci/ or is missing"; fi
    if [ -x "$d/.github/ci/$f" ]; then ok "$f is executable"; else bad "$f is not executable"; fi
  done
  if [ -x "$d/.githooks/pre-push" ]; then ok "the pre-push hook is executable"; else bad "the pre-push hook is not executable"; fi
  if bash -n "$d/.githooks/pre-push" 2> /dev/null; then ok "the pre-push hook parses"; else bad "the pre-push hook does not parse"; fi
  sci_is "$(head -n 1 "$ci")" "# managed-by: claude-computer ci-sync (take this line out and ci-sync leaves the file alone)" "the workflow starts with ci-sync's marker"
  # shellcheck disable=SC2016 # the workflow's text, not an expansion
  if grep -q 'ci_matches "$f" "$CI_MD_SKIP"' "$ci"; then ok "the Markdown step leaves out what CI_MD_SKIP names"; else bad "the Markdown step does not read CI_MD_SKIP"; fi
  sci_is "$(. "$d/.github/ci/config" && printf '%s' "${CI_MD_SKIP-unset}")" "" "config: CI_MD_SKIP is there and empty"
  # CI and the Mac run the same Node: the workflow reads the scaffold's mise.toml
  if [ "$stack" != cli ]; then
    if grep -q '^node = "26"$' "$d/mise.toml" 2> /dev/null && grep -q 'node-version-file: mise.toml' "$ci"; then ok "mise.toml pins Node 26 and the workflow reads it"; else bad "mise.toml does not pin Node 26, or the workflow does not read it"; fi
  fi
  if [ -e "$d/.github/ci/ci-changes.sh" ]; then bad "ci-changes.sh is copied, and nothing in the scaffold uses it"; else ok "no ci-changes.sh"; fi
  case "$stack" in
    web | ssr | site)
      if cmp -s "$d/.github/ci/ci-green.sh" "$ROOT/lib/ci/ci-green.sh"; then ok "ci-green.sh is identical to lib/ci/"; else bad "ci-green.sh differs from lib/ci/ or is missing"; fi
      if [ -x "$d/.github/ci/ci-green.sh" ]; then ok "ci-green.sh is executable"; else bad "ci-green.sh is not executable"; fi ;;
    *) if [ -e "$d/.github/ci/ci-green.sh" ]; then bad "ci-green.sh is copied where there is no deploy"; else ok "no ci-green.sh (no deploy)"; fi ;;
  esac
  if grep -qE 'ci-changes|schedule:|needs\.changes|__CI_' "$ci"; then bad "the workflow still has the changes job, a schedule or a placeholder"; else ok "the workflow has no changes job, no schedule, no placeholder"; fi

  # the config: plain shell; CC_CI is the product's version
  cc="$( . "$d/.github/ci/config" && printf '%s|%s|%s|%s' "${CC_CI-}" "${CI_SKIP-}" "${CI_KEEP-}" "${CORE_PATHS-unset}" )"
  sci_is "${cc%%|*}" "1" "config: CC_CI is 1"
  sci_is "$(cat "$ROOT/lib/ci/VERSION" 2> /dev/null)" "1" "lib/ci/VERSION says 1, the version new-app writes"
  skip="$(printf '%s' "$cc" | cut -d'|' -f2)"
  keep="$(printf '%s' "$cc" | cut -d'|' -f3)"
  sci_is "$skip" "*.md docs/*" "config: CI_SKIP"
  case "$stack" in
    cli) want='.github/* src/* tests/* scripts/*' ;;
    web | ssr | site) want='.github/* src/* public/* content/* e2e/* test/* tests/* drizzle/*' ;;
    mobile) want='.github/* app/* src/* components/* assets/* hooks/* constants/* tests/*' ;;
    desktop) want='.github/* src/* src-tauri/* public/* tests/*' ;;
  esac
  sci_is "$keep" "$want" "config: CI_KEEP for $stack"
  sci_is "$(printf '%s' "$cc" | cut -d'|' -f4)" "" "config: CORE_PATHS is empty"
  if grep -q '^# TEST_BUDGET_UNIT_S=1$' "$d/.github/ci/config" && grep -q '^# TEST_BUDGET_RUN_S=60$' "$d/.github/ci/config"; then ok "config: the budgets are there, commented, with their defaults"; else bad "config: no commented budget defaults"; fi

  if [ "$HAVE_RUBY" -eq 1 ]; then
    # 10 minutes for the check; 15 for a job that also runs end-to-end tests (docs/CI.md, CI rules 7)
    case "$stack" in web | ssr | site) t=15 ;; *) t=10 ;; esac
    sci_is "$(ruby -e "$SCI_WORKFLOW_RB" "$ci" "$t" 2>&1)" "ok" "the workflow is one job: triggers, permissions, concurrency, timeout $t, test-change first"
    pairs=""
    for p in README.md docs/guide.md notes/todo.md TASKS.md DECISIONS.md CLAUDE.md docs/a/b.md \
      .github/workflows/ci.yml .github/ci/config justfile .githooks/pre-push; do
      case "$p" in
        .github/* | justfile | .githooks/*) want=code ;;
        *) want=content ;;
      esac
      pairs="$pairs $p=$want"
    done
    case "$stack" in
      cli) pairs="$pairs src/pkg/__init__.py=code src/README.md=code tests/unit/test_cli.py=code pyproject.toml=code scripts/test_budget.py=code" ;;
      web | ssr | site) pairs="$pairs src/app.ts=code src/notes.md=code public/robots.txt=code content/post.md=code e2e/smoke.spec.ts=code package.json=code" ;;
      mobile) pairs="$pairs app/index.tsx=code app/notes.md=code package.json=code" ;;
      desktop) pairs="$pairs src/main.tsx=code src-tauri/src/main.rs=code src-tauri/README.md=code package.json=code" ;;
    esac
    # what ci-lib.sh says about each one, from the scaffold's own config
    said=""
    for t in $pairs; do
      p="${t%%=*}"
      got="$( export CI_CONFIG="$d/.github/ci/config"; . "$ROOT/lib/ci/ci-lib.sh"; ci_load_config; if ci_is_code "$p"; then echo code; else echo content; fi )"
      sci_is "$got" "${t#*=}" "ci-lib.sh: $p is ${t#*=}"
      said="$said $p=$got"
    done
    # shellcheck disable=SC2086 # one argument per pair
    sci_is "$(ruby -e "$SCI_PATHS_RB" "$ci" $said 2>&1)" "ok" "the workflow's paths filter and the config agree on every sample path"
    case "$stack" in
      cli) want='[2,[["github-actions","/","weekly",7,"chore(deps)",[["actions",null,null]],[]],["uv","/","monthly",7,"chore(deps)",[["minor-and-patch","version-updates",["minor","patch"]],["security","security-updates",null]],[]]]]' ;;
      web | ssr | site) want='[2,[["github-actions","/","weekly",7,"chore(deps)",[["actions",null,null]],[]],["npm","/","monthly",7,"chore(deps)",[["minor-and-patch","version-updates",["minor","patch"]],["security","security-updates",null]],["@playwright/test","playwright"]]]]' ;;
      mobile) want='[2,[["github-actions","/","weekly",7,"chore(deps)",[["actions",null,null]],[]],["npm","/","monthly",7,"chore(deps)",[["minor-and-patch","version-updates",["minor","patch"]],["security","security-updates",null]],[]]]]' ;;
      desktop) want='[2,[["github-actions","/","weekly",7,"chore(deps)",[["actions",null,null]],[]],["npm","/","monthly",7,"chore(deps)",[["minor-and-patch","version-updates",["minor","patch"]],["security","security-updates",null]],[]],["cargo","/src-tauri","monthly",7,"chore(deps)",[["minor-and-patch","version-updates",["minor","patch"]],["security","security-updates",null]],[]]]]' ;;
    esac
    got="$(ruby -e "$SCI_DEPENDABOT_RB" "$d/.github/dependabot.yml" 2>&1)"
    sci_is "$got" "$want" "dependabot.yml: Actions weekly, packages monthly, minor and patch together, security apart, 7-day cooldown"
  else
    printf '    skip the workflow and dependabot checks: no ruby\n'
  fi

  # the justfile: a pre-push recipe, and setup turns the hook on
  if [ "$HAVE_JUST" -eq 1 ]; then
    if just --justfile "$d/justfile" --summary 2> /dev/null | tr ' ' '\n' | grep -qx 'pre-push'; then ok "just pre-push exists"; else bad "no just pre-push recipe"; fi
    case "$stack" in
      cli) want='uv run ruff check .|uv run ruff format --check .|uv run pyright|uv run pytest tests/unit' ;;
      mobile | desktop) want='pnpm lint|pnpm typecheck|pnpm test' ;;
      web) want='pnpm lint|pnpm typecheck|pnpm vitest run --project unit|just related' ;;
      ssr) want='pnpm lint|pnpm vitest run --project unit|just related' ;;
      site) want='pnpm lint|pnpm vitest run --project unit' ;;
    esac
    got="$(just --justfile "$d/justfile" --show pre-push 2> /dev/null | sed -e '/^#/d' -e '/^pre-push/d' -e 's/^ *//' | tr '\n' '|')"
    sci_is "${got%|}" "$want" "just pre-push runs $stack's lint, types and unit tests"
    got="$(just --justfile "$d/justfile" --show setup 2> /dev/null | grep -c 'git config core.hooksPath .githooks')"
    sci_is "$got" "1" "just setup turns the hook on (core.hooksPath)"
  else
    printf '    skip the justfile checks: no just\n'
  fi
}
