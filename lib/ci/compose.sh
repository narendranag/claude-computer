#!/usr/bin/env bash
# compose.sh — the CI files of a project, made from the parts in templates/_shared/ci (and the packs' templates/ci).
# new-app sources it for a new project; ci-sync runs it to bring an existing one up to date. One place says how the
# workflow, the config and dependabot.yml are put together (docs/CI.md; templates/_shared/ci/README.md).
#
# Usage:
#   lib/ci/compose.sh defaults <stack>
#   lib/ci/compose.sh workflow <stack> --skip GLOBS --keep GLOBS [--app-dir DIR]
#   lib/ci/compose.sh config <stack> --version N [--skip GLOBS --keep GLOBS] [--app-dir DIR] [--md-skip FILES]
#   lib/ci/compose.sh dependabot <stack> [--app-dir DIR]
#   lib/ci/compose.sh scripts <stack>
#
# <stack> is cli, web, ssr, site, mobile or desktop. Each command prints the file on stdout.
#   defaults    CI_SKIP, CI_KEEP and CI_INTEGRATION_GLOB for the stack, as three KEY=value lines
#   workflow    .github/workflows/ci.yml: the shared head, its `paths` filter made from --skip and --keep (the same two
#               lists as .github/ci/config), then the stack's steps
#   config      .github/ci/config for a new project; --skip and --keep default to the stack's
#   dependabot  .github/dependabot.yml: Actions, then the stack's packages
#   scripts     the app scripts the stack keeps in its scripts/ folder (the test budget and the deploy-time E2E suite
#               for web, ssr and site), one product-relative path per line; none for the others
# --app-dir DIR: the app is in DIR, not at the repo root. The workflow runs its steps there (the test-change and Markdown
# checks stay at the root), the config remembers it as CI_APP_DIR (and, new, has CI_SKIP='*' and CI_KEEP='DIR/* scripts/*
# .github/*' unless --skip and --keep say otherwise), and Dependabot watches DIR.
#
# Sourced, it defines the ci_* functions below and runs nothing. It needs lib/common.sh already loaded (cc_product_path).
#
# Exit codes: 0 ok · 2 usage · 5 a part is missing
#
# bash 3.2: no arrays, no mapfile.

# ci_stack_ok <stack>: success for a stack that has CI parts.
ci_stack_ok() { case "$1" in cli | web | ssr | site | mobile | desktop) return 0 ;; *) return 1 ;; esac; }

# ci_timeout <stack>: the check job's timeout in minutes: 10, and 15 where the job also runs the @critical E2E tests
# (docs/CI.md, CI rules 7).
ci_timeout() { case "$1" in web | ssr | site) echo 15 ;; *) echo 10 ;; esac; }

# ci_app_scripts <stack>: the product-relative paths of the scripts the stack keeps in <app>/scripts/, one per line.
# new-app copies them and ci-sync keeps them current; both make them executable.
ci_app_scripts() {
  case "$1" in
    web | ssr | site)
      echo "packs/app-cloudflare/templates/scripts/test-budget.mjs"
      echo "packs/app-cloudflare/templates/scripts/e2e-deploy.sh"
      echo "packs/app-cloudflare/templates/scripts/mutate-review.sh"
      echo "packs/app-cloudflare/templates/scripts/flaky-report.sh" ;;
  esac
}

# ci_jobs_dir <stack>: the folder (under the product) with that stack's jobs-<stack>.yml.
ci_jobs_dir() {
  case "$1" in
    web | ssr | site) echo "packs/app-cloudflare/templates/ci" ;;
    mobile | desktop) echo "packs/app-native/templates/ci" ;;
    *) echo "templates/_shared/ci" ;;
  esac
}

# ci_defaults <stack>: sets ci_skip, ci_keep and ci_integration (what each is: .github/ci/config).
ci_defaults() {
  ci_skip='*.md docs/*'
  case "$1" in
    cli)     ci_keep='.github/* src/* tests/* scripts/*'; ci_integration='tests/integration/*' ;;
    web | ssr | site) ci_keep='.github/* src/* public/* content/* e2e/* test/* tests/* drizzle/*'; ci_integration='test/integration/*' ;;
    mobile)  ci_keep='.github/* app/* src/* components/* assets/* hooks/* constants/* tests/*'; ci_integration='test/integration/*' ;;
    desktop) ci_keep='.github/* src/* src-tauri/* public/* tests/*'; ci_integration='test/integration/*' ;;
  esac
}

# ci_app_defaults <app-dir>: sets ci_skip and ci_keep for an app in a subfolder: everything outside the app is content for
# this workflow, except the repo's scripts and .github.
ci_app_defaults() {
  ci_skip='*'
  ci_keep="$1/* scripts/* .github/*"
}

# ci_path_glob <glob>: one CI_SKIP or CI_KEEP glob (a shell `case` glob, `*` crosses `/`) as a GitHub `paths` pattern: a
# glob with no `/` matches at any depth, and a trailing `/*` means everything below. Those are the only shapes the lists
# use.
ci_path_glob() {
  local g="$1"
  case "$g" in */\*) g="${g%\*}**" ;; esac
  case "$g" in */*) ;; *) g="**/$g" ;; esac
  printf '%s' "$g"
}

# ci_part <stack> <file>: the path of a part, or fail naming it.
ci_part() {
  local f
  f="$(cc_product_path "$2")"
  [ -f "$f" ] || { cc_err "no CI part $f for $1"; return 5; }
  printf '%s' "$f"
}

# ci_compose_workflow <stack> <skip> <keep> [app-dir]: the workflow on stdout. The `paths` filter is made from the two
# lists: "**" includes everything, a `!` pattern removes the notes, and a later pattern puts the code back.
ci_compose_workflow() {
  local stack="$1" skip="$2" keep="$3" app="${4:-}" head jobs paths g text
  head="$(ci_part "$stack" templates/_shared/ci/head.yml)" || return $?
  jobs="$(ci_part "$stack" "$(ci_jobs_dir "$stack")/jobs-$stack.yml")" || return $?
  paths='      - "**"'
  set -f
  for g in $skip; do paths="$paths"$'\n'"      - \"!$(ci_path_glob "$g")\""; done
  for g in $keep; do paths="$paths"$'\n'"      - \"$(ci_path_glob "$g")\""; done
  set +f
  text="$(cat "$head")"
  text="${text//__CI_PATHS__/$paths}"
  text="${text//__CI_TIMEOUT__/$(ci_timeout "$stack")}"
  { printf '%s\n' "$text"; cat "$jobs"; } | ci_in_app_dir "$app"
}

# ci_in_app_dir <app-dir>: a workflow on stdin, made to run its steps in <app-dir>. The job's default working directory is
# the app; the test-change and Markdown checks read git history and the notes, so they run at the root; a step that
# sources ci-lib.sh finds it from $GITHUB_WORKSPACE. With no app-dir the workflow passes through.
ci_in_app_dir() {
  local app="$1"
  if [ -z "$app" ]; then cat; return 0; fi
  # shellcheck disable=SC2016 # the awk program and the sed replacement are single-quoted on purpose; $GITHUB_WORKSPACE is the workflow's
  awk -v app="$app" '
    /^    timeout-minutes:/ {
      print
      print "    # The app is in " app "/ (CI_APP_DIR in .github/ci/config): every step starts there, except the two marked."
      print "    defaults:"
      print "      run:"
      print "        working-directory: " app
      next
    }
    /^      - name: (Test-change check|Markdown is Prettier-formatted)$/ { at_root = 1 }
    at_root && /^        run:/ { print "        working-directory: ."; at_root = 0 }
    /^ +node-version-file: mise\.toml$/ { sub(/mise\.toml$/, app "/mise.toml") }   # a `uses:` step starts at the root
    { print }
  ' | sed 's|^\( *\)\. \.github/ci/ci-lib\.sh$|\1. "$GITHUB_WORKSPACE/.github/ci/ci-lib.sh"|'
}

# ci_compose_config <stack> <version> <skip> <keep> <integration-glob> [app-dir] [md-skip]: .github/ci/config for a new
# project. With an app-dir everything outside it is content for this workflow, and the notes only a hand edit changes.
ci_compose_config() {
  local stack="$1" version="$2" skip="$3" keep="$4" integration="$5" app="${6:-}" md="${7:-}" cfg appline="# CI_APP_DIR=''"
  cfg="$(cat "$(ci_part "$stack" templates/_shared/ci/config)")" || return $?
  if [ -n "$app" ]; then appline="CI_APP_DIR='$app'"; fi
  cfg="${cfg//__CC_CI__/$version}"
  cfg="${cfg//__CI_APP_DIR_LINE__/$appline}"
  cfg="${cfg//__CI_MD_SKIP__/$md}"
  cfg="${cfg//__CI_SKIP__/$skip}"
  cfg="${cfg//__CI_KEEP__/$keep}"
  cfg="${cfg//__CI_INTEGRATION_GLOB__/$integration}"
  printf '%s\n' "$cfg"
}

# ci_compose_dependabot <stack> [app-dir]: Actions, then the stack's packages (Playwright is pinned, so the bot leaves it
# where there is one).
ci_compose_dependabot() {
  local stack="$1" app="${2:-}" src deps eco block dir f
  src="$(cc_product_path templates/_shared/ci)"
  for f in dependabot-head.yml dependabot-packages.yml dependabot-playwright.yml; do
    [ -f "$src/$f" ] || { cc_err "no CI part $src/$f for $stack"; return 5; }
  done
  dir="${app:+/$app}"
  deps="$(cat "$src/dependabot-head.yml")"
  eco=npm; [ "$stack" != cli ] || eco=uv
  block="$(cat "$src/dependabot-packages.yml")"
  block="${block//__ECOSYSTEM__/$eco}"
  deps="$deps"$'\n'"${block//__DIRECTORY__/${dir:-/}}"
  case "$stack" in web | ssr | site) deps="$deps"$'\n'"$(cat "$src/dependabot-playwright.yml")" ;; esac
  if [ "$stack" = desktop ]; then
    block="$(cat "$src/dependabot-packages.yml")"
    block="${block//__ECOSYSTEM__/cargo}"
    deps="$deps"$'\n'"${block//__DIRECTORY__/$dir/src-tauri}"
  fi
  printf '%s\n' "$deps"
}

# ---------------------------------------------------------------- the command line
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -euo pipefail
  . "$(dirname "$0")/../common.sh"
  cc_wants_help "$@"
  cmd="${1:-}"; stack="${2:-}"
  [ -n "$cmd" ] && [ -n "$stack" ] || { cc_usage >&2; exit "$EX_USAGE"; }
  shift 2
  ci_stack_ok "$stack" || cc_die "$EX_USAGE" "unknown stack '$stack': cli, web, ssr, site, mobile or desktop"
  skip="" keep="" version="" app="" md="" have_skip=0 have_keep=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --skip) skip="${2?--skip needs a value}"; have_skip=1; shift 2 ;;
      --keep) keep="${2?--keep needs a value}"; have_keep=1; shift 2 ;;
      --version) version="${2?--version needs a value}"; shift 2 ;;
      --app-dir) app="${2?--app-dir needs a value}"; shift 2 ;;
      --md-skip) md="${2?--md-skip needs a value}"; shift 2 ;;
      *) cc_usage >&2; exit "$EX_USAGE" ;;
    esac
  done
  ci_defaults "$stack"
  if [ -n "$app" ] && [ "$cmd" = config ]; then ci_app_defaults "$app"; fi
  case "$cmd" in
    defaults) printf 'CI_SKIP=%s\nCI_KEEP=%s\nCI_INTEGRATION_GLOB=%s\n' "$ci_skip" "$ci_keep" "$ci_integration" ;;
    workflow)
      [ "$have_skip" -eq 1 ] && [ "$have_keep" -eq 1 ] || cc_die "$EX_USAGE" "workflow needs --skip and --keep"
      ci_compose_workflow "$stack" "$skip" "$keep" "$app" ;;
    config)
      [ -n "$version" ] || cc_die "$EX_USAGE" "config needs --version"
      if [ "$have_skip" -eq 1 ]; then ci_skip="$skip"; fi
      if [ "$have_keep" -eq 1 ]; then ci_keep="$keep"; fi
      ci_compose_config "$stack" "$version" "$ci_skip" "$ci_keep" "$ci_integration" "$app" "$md" ;;
    dependabot) ci_compose_dependabot "$stack" "$app" ;;
    scripts) ci_app_scripts "$stack" ;;
    *) cc_usage >&2; exit "$EX_USAGE" ;;
  esac
fi
