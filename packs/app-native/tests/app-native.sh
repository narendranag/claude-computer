#!/usr/bin/env bash
# packs/app-native/tests/app-native.sh — `new-app mobile` and `new-app desktop` from the app-native pack, offline,
# against stand-ins for pnpm and gh, then each scaffold against the brain standard.
#
# Usage: ./packs/app-native/tests/app-native.sh
#
# `pnpm` and `gh` are stubs that log their calls and write the few files the real scaffolders write (found by running
# `pnpm create expo-app` and `pnpm create tauri-app` for real, 2026-11-30): a package.json, a README.md, a .gitignore,
# app.json for Expo, src-tauri/tauri.conf.json for Tauri. `pnpm pkg set` edits package.json with jq, as the real one
# does. node, git and brains-audit are real; gitleaks is whatever is installed. Nothing here installs a package or
# reaches the network.
#
# Cases: (1) with the pack off, each target exits 5 and says `claude-computer pack add app-native`, and makes nothing ·
# (2) with it on, per target: the files, no placeholder, the stack calls (the scaffolder's flags, Biome and vitest
# installed, the scripts set, Biome's first pass, in that order), package.json's scripts, the app id placeholder
# (mobile: app.json; desktop: the --identifier flag), a name that starts with a digit gets a valid Android package,
# biome.json and the tsconfig parse, the justfile has setup/test/lint/typecheck/run, CI version 1 (one job, a paths filter
# that agrees with .github/ci/config, the hook, dependabot.yml; tests/lib/scaffold-ci.sh), there is no deploy gate, brains-audit finds nothing · (3) --dry-run changes nothing · (4) the
# pack's skills and plugin, and nothing of any owner in the pack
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
command -v uv > /dev/null || { echo "uv is required (brains-audit is a uv script)" >&2; exit 1; }
command -v jq > /dev/null || { echo "jq is required" >&2; exit 1; }
command -v node > /dev/null || { echo "node is required (new-app mobile writes app.json with it)" >&2; exit 1; }
export HAVE_RUBY=0; command -v ruby > /dev/null && HAVE_RUBY=1
HAVE_JUST=0; command -v just > /dev/null && HAVE_JUST=1
HAVE_BIOME=0; command -v biome > /dev/null && HAVE_BIOME=1

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-app-native-test.XXXXXX")" && pwd -P)"
. tests/home.sh
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT

export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
export GIT_CONFIG_GLOBAL=/dev/null
export CC_STATE="$WORK/state"
export HOME="$WORK/home"
mkdir -p "$HOME"
unset XDG_STATE_HOME

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
has() { if [ -e "$1/$2" ]; then ok "has $2"; else bad "missing $2"; fi; }
hasnt() { if [ -e "$1/$2" ]; then bad "should not have $2"; else ok "no $2"; fi; }
says() { if grep -qF -- "$2" "$1"; then ok "$(basename "$1") says: $2"; else bad "$(basename "$1") has no '$2'"; fi; }
lacks() { if grep -qF -- "$2" "$1"; then bad "$(basename "$1") has '$2'"; else ok "$(basename "$1") lacks: $2"; fi; }
banner() { printf '\n%s\n' "== $1"; }

# ---------------------------------------------------------------- stand-ins
STUBS="$WORK/stubs"
mkdir -p "$STUBS"
export STUB_LOG="$WORK/calls.log"
: > "$STUB_LOG"
cat > "$STUBS/pnpm" << 'EOF'
#!/usr/bin/env bash
# Stub: the two `pnpm create` scaffolders write what the real ones write; `pkg set` edits package.json; every other
# call only logs.
echo "pnpm $*" >> "$STUB_LOG"
case "${1:-}" in
  create)
    case "$2" in
      expo-app@latest)
        dir="$3"
        # the real one also writes AGENTS.md and .claude/settings.json unless told not to
        case " $* " in *" --no-agents-md "*) ;; *) mkdir -p "$dir/.claude"; echo "{}" > "$dir/.claude/settings.json"; echo "agents" > "$dir/AGENTS.md" ;; esac
        mkdir -p "$dir/src/app" "$dir/assets"
        printf '{\n  "name": "%s",\n  "main": "expo-router/entry",\n  "scripts": {\n    "start": "expo start",\n    "lint": "expo lint"\n  }\n}\n' "$(basename "$dir")" > "$dir/package.json"
        printf '{\n  "expo": {\n    "name": "%s",\n    "slug": "%s",\n    "scheme": "starter",\n    "ios": { "icon": "./assets/expo.icon" },\n    "android": { "predictiveBackGestureEnabled": false }\n  }\n}\n' "$(basename "$dir")" "$(basename "$dir")" > "$dir/app.json"
        printf '{\n  "extends": "expo/tsconfig.base",\n  "compilerOptions": { "strict": true }\n}\n' > "$dir/tsconfig.json"
        printf '# Welcome to your Expo app\n' > "$dir/README.md"
        printf 'node_modules/\n.expo/\ndist/\n/ios\n/android\n' > "$dir/.gitignore" ;;
      tauri-app@latest)
        name="$3"; id=""
        while [ $# -gt 0 ]; do [ "$1" = "--identifier" ] && id="$2"; shift; done
        mkdir -p "$name/src" "$name/src-tauri"
        printf '{\n  "name": "%s",\n  "scripts": {\n    "dev": "vite",\n    "build": "tsc && vite build",\n    "tauri": "tauri"\n  }\n}\n' "$name" > "$name/package.json"
        printf '{\n  "productName": "%s",\n  "identifier": "%s"\n}\n' "$name" "$id" > "$name/src-tauri/tauri.conf.json"
        printf '{\n  "compilerOptions": { "strict": true },\n  "include": ["src"]\n}\n' > "$name/tsconfig.json"
        printf '# Tauri + React + Typescript\n' > "$name/README.md"
        printf 'node_modules\ndist\n' > "$name/.gitignore"
        printf 'src-tauri/target/\n' > "$name/src-tauri/.gitignore" ;;
      *) echo "stub pnpm: unexpected: $*" >&2; exit 9 ;;
    esac ;;
  pkg)
    [ "${2:-}" = set ] || exit 0
    shift 2
    for kv in "$@"; do
      key="${kv%%=*}"; val="${kv#*=}"
      jq --arg k "${key#scripts.}" --arg v "$val" '.scripts[$k] = $v' package.json > package.json.tmp && mv package.json.tmp package.json
    done ;;
esac
exit 0
EOF
cat > "$STUBS/gh" << 'EOF'
#!/usr/bin/env bash
echo "gh $*" >> "$STUB_LOG"
exit 0
EOF
chmod +x "$STUBS"/*
PATH="$STUBS:$ROOT/bin:$PATH"

OUT="$WORK/out.txt"
ERR="$WORK/err.txt"
run() { "$@" > "$OUT" 2> "$ERR"; }

# The CI files every scaffold has (docs/CI.md), shared with the other targets' tests.
. "$ROOT/tests/lib/scaffold-ci.sh"

# ---------------------------------------------------------------- (1) the pack is off
banner "(off) the pack is not turned on"
for t in mobile desktop; do
  run new-app "$t" "off-$t" --dir "$WORK/off" --no-remote
  is "$?" "5" "new-app $t exits 5"
  says "$ERR" "claude-computer pack add app-native"
  hasnt "$WORK/off" "off-$t"
done
is "$(wc -l < "$STUB_LOG" | tr -d ' ')" "0" "no scaffolder was called"
printf '# enabled = ["app-native"] in a comment is not on\nenabled = ["research"]\n' > "$CC_HOME/packs.toml"
run new-app mobile off-comment --dir "$WORK/off" --no-remote
is "$?" "5" "another pack on, and the name only in a comment, is still off"

# ---------------------------------------------------------------- (2) one target
TOML="$CC_HOME/brains.toml"
: > "$TOML"
printf '# the pack, turned on\nenabled = [\n  "research",\n  "app-native",\n]\n' > "$CC_HOME/packs.toml"

# Run the Expo and Tauri checks that both targets share, for the project at $d named $name.
common() {
  t="$1"; name="$2"; d="$3"
  # .mts for Expo, whose package.json is CommonJS; the Tauri template's is "type": "module"
  vc=vitest.config.ts; [ "$t" = mobile ] && vc=vitest.config.mts
  for f in README.md CLAUDE.md TASKS.md DECISIONS.md .gitignore .editorconfig .envrc justfile package.json biome.json \
    tests .githooks/pre-commit .github/workflows/ci.yml .github/ci/config .github/dependabot.yml; do
    has "$d" "$f"
  done
  # new-app makes docs/ with docs-build, which needs pandoc; without it, it skips docs/ and says how to add it later
  if command -v pandoc > /dev/null; then has "$d" docs; else printf '    skip docs/: no pandoc here, so new-app skipped it\n'; fi
  for s in Now Next Later Done; do says "$d/TASKS.md" "## $s"; done
  says "$d/README.md" "# $name"
  left="$(grep -rIl -e '__NAME__' -e '__PKG__' -e '__CI_' -e '__PLAYWRIGHT_VERSION__' "$d" --exclude-dir=node_modules --exclude-dir=.git 2> /dev/null | tr '\n' ' ')"
  is "$left" "" "no placeholder is left"
  lacks "$d/CLAUDE.md" "FLEET.md"
  lacks "$d/CLAUDE.md" "Bugsink"
  is "$(git -C "$d" status --porcelain | wc -l | tr -d ' ')" "0" "everything is committed"
  is "$(git -C "$d" config --get core.hooksPath)" ".githooks" "core.hooksPath names .githooks"
  [ -x "$d/.githooks/pre-commit" ] && ok "the hook is executable" || bad "the hook is not executable"
  is "$(grep -rIli -e 'nativewind' -e 'create-next-app' "$d/CLAUDE.md" "$d/README.md" 2> /dev/null | tr '\n' ' ')" "" "the docs name no NativeWind or Next.js"

  # the stack calls, in order: the scaffolder, then Biome and vitest, then the scripts, then Biome's first pass
  c="$(grep -n -e '^pnpm create' "$STUB_LOG" | tail -1 | cut -d: -f1)"
  a="$(grep -n -e '^pnpm add -D vitest @biomejs/biome$' "$STUB_LOG" | tail -1 | cut -d: -f1)"
  p="$(grep -n -e '^pnpm pkg set scripts.lint=biome check \. ' "$STUB_LOG" | tail -1 | cut -d: -f1)"
  b="$(grep -n -e '^pnpm exec biome check --write \.$' "$STUB_LOG" | tail -1 | cut -d: -f1)"
  if [ -n "$c" ] && [ -n "$a" ] && [ -n "$p" ] && [ -n "$b" ] && [ "$c" -lt "$a" ] && [ "$a" -lt "$p" ] && [ "$p" -lt "$b" ]; then
    ok "pnpm: create, add Biome and vitest, set the scripts, Biome's first pass (in that order)"
  else
    bad "the pnpm calls are missing or out of order: $(cat "$STUB_LOG" | tr '\n' ';')"
  fi

  # package.json
  is "$(jq -r '.scripts.lint' "$d/package.json")" "biome check ." "package.json: lint is biome check ."
  is "$(jq -r '.scripts.test' "$d/package.json")" "vitest run --passWithNoTests" "package.json: test is vitest"
  jq -e '.scripts.typecheck | test("tsc")' "$d/package.json" > /dev/null && ok "package.json: typecheck runs tsc" || bad "package.json has no typecheck"
  is "$(jq -r '.scripts.tauri // .scripts.start' "$d/package.json" | cut -c1-4)" "$([ "$t" = mobile ] && echo expo || echo taur)" "package.json: the scaffolder's own scripts are kept"

  # Biome's own files parse, and Biome passes on what the template adds
  jq -e . "$d/biome.json" > /dev/null && ok "biome.json parses" || bad "biome.json does not parse"
  is "$(jq -r '.linter.enabled' "$d/biome.json")" "true" "biome.json: the linter is on"
  if [ "$HAVE_BIOME" -eq 1 ]; then
    (cd "$d" && biome check biome.json tests "$vc") > "$OUT" 2>&1 && ok "biome check passes on biome.json, the vitest config and tests/" || bad "biome check fails: $(head -c 600 "$OUT")"
  else
    printf '    skip biome: not installed\n'
  fi

  # the justfile
  if [ "$HAVE_JUST" -eq 1 ]; then
    just --justfile "$d/justfile" --summary > "$OUT" 2>&1 && ok "the justfile parses" || bad "the justfile does not parse: $(head -c 300 "$OUT")"
    for r in setup test lint typecheck run; do grep -qw "$r" "$OUT" && ok "just $r" || bad "no just $r recipe"; done
  else
    printf '    skip the justfile checks: no just\n'
  fi
  lacks "$d/justfile" "ci-green"
  lacks "$d/justfile" "pnpm biome"
  hasnt "$d" ".github/ci/ci-green.sh"

  # the workflow
  ci="$d/.github/workflows/ci.yml"
  says "$ci" "workflow_dispatch:"
  says "$ci" "pnpm lint"
  says "$ci" "pnpm typecheck"
  says "$ci" "pnpm test"
  # the pnpm store is cached (setup-node reads the lockfile; pnpm is installed first, so it can find the store), and
  # the install is the frozen one, so a lockfile out of step with package.json fails here
  says "$ci" "pnpm/action-setup@"
  says "$ci" "cache: pnpm"
  says "$ci" "pnpm install --frozen-lockfile"
  lacks "$ci" "npm install -g pnpm"
  # cheap before expensive: lint, then types, then tests, then the build or the bundle
  l="$(grep -n 'run: pnpm lint$' "$ci" | cut -d: -f1)"; y="$(grep -n 'run: pnpm typecheck$' "$ci" | cut -d: -f1)"
  e="$(grep -n 'run: pnpm test$' "$ci" | cut -d: -f1)"; u="$(grep -nE 'run: pnpm (bundle|build)$' "$ci" | cut -d: -f1)"
  if [ -n "$l" ] && [ -n "$y" ] && [ -n "$e" ] && [ -n "$u" ] && [ "$l" -lt "$y" ] && [ "$y" -lt "$e" ] && [ "$e" -lt "$u" ]; then
    ok "the workflow runs lint, typecheck, test, then the build, in that order"
  else
    bad "the workflow's steps are missing or out of order (lint $l, typecheck $y, test $e, build $u)"
  fi

  # the test settings of docs/TESTING.md, in the one config both vitest and the editor read
  v="$d/$vc"
  has "$d" "$vc"
  for s in 'retry: 0' 'allowOnly: false' 'restoreMocks: true' 'unstubGlobals: true'; do says "$v" "$s"; done
  # the example tests: a table of literal cases, no weak "is truthy" assertion, nothing skipped
  for f in "$d"/tests/*.test.ts; do
    says "$f" "test.each"
    lacks "$f" "toBeTruthy"
    lacks "$f" ".skip"
  done
  # CI version 1: one job, the paths filter and the config in agreement, the config, the hook, dependabot.yml
  scaffold_ci "$d" "$t"

  # the standard, as brains-audit reads it
  printf '[[brain]]\nname = "%s"\npath = "%s"\n\n' "$name" "$d" >> "$TOML"
  json="$(brains-audit "$name" --json 2> "$WORK/audit.err")"
  is "$(printf '%s' "$json" | jq -c '.[0].kinds' 2> /dev/null)" '["every","code"]' "brains-audit sees a code brain"
  is "$(printf '%s' "$json" | jq -c '.[0].findings' 2> /dev/null)" '[]' "brains-audit: no findings"
  is "$(printf '%s' "$json" | jq -c '.[0].not_checked' 2> /dev/null)" '[]' "brains-audit: nothing unchecked"
  is "$(printf '%s' "$json" | jq -c '.[0].checks["fast-ci"].state' 2> /dev/null)" '"pass"' "brains-audit: fast CI passes"
  is "$(printf '%s' "$json" | jq -c '.[0].checks.hook.state' 2> /dev/null)" '"pass"' "brains-audit: the hook passes"
}

banner "(mobile) new-app mobile demo-mobile"
CASE="$WORK/case-mobile"; mkdir -p "$CASE"
: > "$STUB_LOG"
run new-app mobile demo-mobile --dir "$CASE" --no-remote
is "$?" "0" "new-app exits 0 ($(head -c 300 "$ERR" | tr '\n' ' '))"
d="$CASE/demo-mobile"
is "$(tail -1 "$OUT")" "$d" "prints the folder"
grep -q '^pnpm create expo-app@latest .*demo-mobile --template default --no-agents-md$' "$STUB_LOG" && ok "create-expo-app: the default template, no AGENTS.md" || bad "create-expo-app was called as: $(grep '^pnpm create' "$STUB_LOG")"
hasnt "$d" "AGENTS.md"
hasnt "$d" ".claude"
common mobile demo-mobile "$d"
for f in app-env.d.ts tsconfig.check.json tests/app-config.test.ts app.json; do has "$d" "$f"; done
is "$(jq -r '.scripts.typecheck' "$d/package.json")" "tsc -p tsconfig.check.json --noEmit" "mobile: typecheck uses tsconfig.check.json"
is "$(jq -r '.scripts.bundle' "$d/package.json")" "expo export --platform ios --platform android --output-dir dist" "mobile: bundle exports for iOS and Android"
jq -e '.extends == "./tsconfig.json" and (.exclude | index("**/*.web.tsx"))' "$d/tsconfig.check.json" > /dev/null && ok "tsconfig.check.json extends tsconfig.json and leaves out the web files" || bad "tsconfig.check.json is wrong"
is "$(cat "$d/app-env.d.ts")" '/// <reference types="expo/types" />' "app-env.d.ts references Expo's types (expo-env.d.ts is generated, git-ignored)"
is "$(jq -r '.expo.ios.bundleIdentifier' "$d/app.json")" "com.example.demomobile" "app.json: iOS bundle id is a com.example placeholder"
is "$(jq -r '.expo.android.package' "$d/app.json")" "com.example.demomobile" "app.json: Android package is the same placeholder, no dash"
is "$(jq -r '.expo.ios.icon, .expo.android.predictiveBackGestureEnabled, .expo.scheme' "$d/app.json" | tr '\n' ' ')" "./assets/expo.icon false starter " "app.json: the scaffolder's own keys are kept"
says "$d/CLAUDE.md" "docs.expo.dev/llms.txt"
says "$d/CLAUDE.md" "com.example.<name>"
says "$d/justfile" "pnpm dlx eas-cli build"
says "$d/.github/workflows/ci.yml" "pnpm typecheck"
says "$d/.github/workflows/ci.yml" "pnpm bundle"
lacks "$d/justfile" "pnpm eas "
if [ "$HAVE_BIOME" -eq 1 ]; then
  (cd "$d" && biome check app-env.d.ts tsconfig.check.json) > "$OUT" 2>&1 && ok "biome check passes on tsconfig.check.json and app-env.d.ts" || bad "biome check fails: $(head -c 600 "$OUT")"
fi
# the same two checks the test file makes, applied here
is "$(jq -r '.expo.android.package' "$d/app.json" | grep -cE '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$')" "1" "the Android package matches the test's pattern"

banner "(mobile) a name that starts with a digit"
run new-app mobile 3d-game --dir "$CASE" --no-remote
is "$?" "0" "new-app mobile 3d-game exits 0"
is "$(jq -r '.expo.android.package' "$CASE/3d-game/app.json")" "com.example.app3dgame" "the Android package gets a letter first: no segment starts with a digit"

banner "(desktop) new-app desktop demo-desktop"
CASE="$WORK/case-desktop"; mkdir -p "$CASE"
: > "$STUB_LOG"
run new-app desktop demo-desktop --dir "$CASE" --no-remote
is "$?" "0" "new-app exits 0 ($(head -c 300 "$ERR" | tr '\n' ' '))"
d="$CASE/demo-desktop"
is "$(tail -1 "$OUT")" "$d" "prints the folder"
grep -q '^pnpm create tauri-app@latest demo-desktop --manager pnpm --template react-ts --identifier com.example.demo-desktop --yes$' "$STUB_LOG" && ok "create-tauri-app: react-ts, pnpm, a com.example identifier" || bad "create-tauri-app was called as: $(grep '^pnpm create' "$STUB_LOG")"
common desktop demo-desktop "$d"
has "$d" "tests/config.test.ts"
has "$d" "src-tauri/tauri.conf.json"
is "$(jq -r '.scripts.typecheck' "$d/package.json")" "tsc --noEmit" "desktop: typecheck is tsc --noEmit"
is "$(jq -r '.scripts.build' "$d/package.json")" "tsc && vite build" "desktop: the scaffolder's build script is kept (CI runs it)"
is "$(jq -r '.identifier' "$d/src-tauri/tauri.conf.json")" "com.example.demo-desktop" "tauri.conf.json: the identifier is a com.example placeholder"
jq -e '.files.includes | index("!src-tauri")' "$d/biome.json" > /dev/null && ok "biome.json leaves out src-tauri" || bad "biome.json does not leave out src-tauri"
says "$d/CLAUDE.md" "com.example.<name>"
says "$d/CLAUDE.md" "Cargo.lock"
says "$d/CLAUDE.md" '"csp": null'
says "$d/justfile" "pnpm tauri build --debug"
says "$d/.github/workflows/ci.yml" "pnpm build"
# no Rust in CI: the front end only (docs/CI.md; `just build-debug` is the Rust proof, on a Mac)
for w in cargo rustup rust-toolchain "tauri build"; do lacks "$d/.github/workflows/ci.yml" "$w"; done
grep -qx 'src-tauri/target/' "$d/.gitignore" && ok ".gitignore keeps src-tauri/target/ out" || bad ".gitignore does not ignore src-tauri/target/"
lacks "$d/CLAUDE.md" "signed, notarized .dmg from GitHub Actions"

# ---------------------------------------------------------------- (3) dry run
banner "(dry-run) changes nothing"
for t in mobile desktop; do
  : > "$STUB_LOG"
  run new-app "$t" "dry-$t" --dir "$WORK/dry" --dry-run
  is "$?" "0" "new-app $t --dry-run exits 0"
  hasnt "$WORK/dry" "dry-$t"
  is "$(grep -c -e '^pnpm' "$STUB_LOG" | tr -d ' ')" "0" "--dry-run runs no pnpm"
  says "$ERR" "pnpm"
done

# ---------------------------------------------------------------- (4) the pack itself
banner "(pack) skills, plugin, and nothing of an owner"
P="$ROOT/packs/app-native"
for s in expo-app desktop-app; do
  f="$P/plugin/skills/$s/SKILL.md"
  has "$P" "plugin/skills/$s/SKILL.md"
  is "$(sed -n 's/^name: //p' "$f" | head -1)" "$s" "$s: the skill's name matches its folder"
  [ "$(wc -l < "$f" | tr -d ' ')" -lt 120 ] && ok "$s is short" || bad "$s is over 120 lines"
  ext=ts; [ "$s" = expo-app ] && ext=mts
  says "$f" "Tests go in \`tests/\` and run under \`vitest.config.$ext\`"
  says "$f" "load the \`testing\` skill"
done
is "$(jq -r '.name' "$P/plugin/.claude-plugin/plugin.json")" "operator-app-native" "the plugin is operator-app-native"
is "$(jq -r '.plugins[] | select(.name == "operator-app-native") | .source' "$ROOT/.claude-plugin/marketplace.json")" "./packs/app-native/plugin" "the marketplace lists it"
is "$(grep -rIlEi -e '[n]arendra' -e '[m]arain' -e 'nag\.family' -e 'family\.nag' -e 'poppies' -e '\bmini\b' "$P/plugin" "$P/templates" "$P/PACK.toml" | tr '\n' ' ')" "" "nothing of an owner in the plugin, the templates or PACK.toml"
says "$P/PACK.toml" 'brew = ["node", "pnpm", "just", "rustup"]'
says "$P/PACK.toml" 'secrets = []'

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
