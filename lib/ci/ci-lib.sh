#!/usr/bin/env bash
# ci-lib.sh — what ci-changes.sh, ci-green.sh and a project's own CI scripts share: the project's
# .github/ci/config and the one definition of "content". Sourced, never run. Copied with them.
#
# After `ci_load_config`:
#   CC_CI                     the version of the CI files this project carries (empty if the config has none)
#   CI_SKIP CI_KEEP           what is content: shell `case` globs, `*` crosses `/`
#   CORE_PATHS                the paths a change must pass mutate-review for before it merges
#   CI_APP_DIR                the folder the app lives in when it is not the repo root (empty: the root)
#   CI_MD_SKIP                the notes the Markdown check leaves out (space separated file names; empty: none)
#   TEST_BUDGET_UNIT_S TEST_BUDGET_INTEGRATION_S TEST_BUDGET_RUN_S CI_INTEGRATION_GLOB
#                             the test time budgets and which files are integration tests
#   ci_is_code <path>         true when the path is not content (KEEP wins over SKIP)
#   ci_matches <path> <globs> true when the path matches one of the globs
#
# The config is plain shell, assignments only. It is `$CI_CONFIG` if that is set (a file that is not there
# is an error: exit 5), otherwise `.github/ci/config` in the top folder of the repository the caller is in
# (the working folder when there is no repository). With no config at all the defaults below apply. A
# variable set in the environment beats the config, even set to the empty string, so a workflow step can
# say `env: CI_SKIP: "…"` for one run.
#
# Exit codes follow the product's: 1 failed · 2 usage · 3 a tool is missing · 5 no config.
#
# bash 3.2: no arrays, no mapfile, no namerefs.
# shellcheck disable=SC2034 # used by the scripts that source this
EX_FAIL=1 EX_USAGE=2 EX_DEPS=3 EX_CONFIG=5

# The variables a config may set. Anything else in it is the caller's business.
CI_CONFIG_VARS="CC_CI CI_SKIP CI_KEEP CORE_PATHS CI_APP_DIR CI_MD_SKIP TEST_BUDGET_UNIT_S TEST_BUDGET_INTEGRATION_S TEST_BUDGET_RUN_S CI_INTEGRATION_GLOB"

# Notes and data, and the folders that hold code. A file in neither list is code, so the safe error is a
# longer CI_KEEP, never a shorter one.
CI_DEFAULT_SKIP='*.md docs/*'
CI_DEFAULT_KEEP='src/* public/* content/* test/* tests/* e2e/* lib/* bin/* scripts/*'

ci_load_config() {
  local cfg v top
  if [ -n "${CI_CONFIG:-}" ]; then
    cfg="$CI_CONFIG"
    [ -f "$cfg" ] || {
      echo "${0##*/}: no CI config at $cfg" >&2
      exit "$EX_CONFIG"
    }
  else
    top="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
    cfg="$top/.github/ci/config"
  fi

  # Remember what the environment already says, read the config, then put the environment back on top.
  for v in $CI_CONFIG_VARS; do
    if [ -n "${!v+x}" ]; then eval "_ci_env_$v=\"\${$v}\""; fi
  done
  if [ -f "$cfg" ]; then
    # shellcheck source=/dev/null
    . "$cfg"
  fi
  for v in $CI_CONFIG_VARS; do
    if [ -n "$(eval "echo \${_ci_env_$v+x}")" ]; then eval "$v=\"\$_ci_env_$v\""; fi
  done

  CI_SKIP="${CI_SKIP-$CI_DEFAULT_SKIP}"
  CI_KEEP="${CI_KEEP-$CI_DEFAULT_KEEP}"
  CC_CI="${CC_CI-}" CORE_PATHS="${CORE_PATHS-}" CI_APP_DIR="${CI_APP_DIR-}" CI_MD_SKIP="${CI_MD_SKIP-}"
  TEST_BUDGET_UNIT_S="${TEST_BUDGET_UNIT_S-}" TEST_BUDGET_INTEGRATION_S="${TEST_BUDGET_INTEGRATION_S-}"
  TEST_BUDGET_RUN_S="${TEST_BUDGET_RUN_S-}" CI_INTEGRATION_GLOB="${CI_INTEGRATION_GLOB-}"
  # shellcheck disable=SC2086,SC2163 # the names, split on purpose
  export $CI_CONFIG_VARS
}

# True when $1 matches one of the globs in $2. Globbing is off while the list is split, so a pattern is
# never expanded against the working folder.
ci_matches() {
  local f="$1" pat rc=1
  set -f
  for pat in $2; do
    # shellcheck disable=SC2254 # a glob on purpose
    case "$f" in $pat) rc=0; break ;; esac
  done
  set +f
  return "$rc"
}

# True when the path is not content: it matches CI_KEEP, or it does not match CI_SKIP.
ci_is_code() {
  ci_matches "$1" "$CI_KEEP" || ! ci_matches "$1" "$CI_SKIP"
}
