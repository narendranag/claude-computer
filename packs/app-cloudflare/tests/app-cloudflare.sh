#!/usr/bin/env bash
# packs/app-cloudflare/tests/app-cloudflare.sh — `new-app web|ssr|site` from the app-cloudflare pack, offline,
# against stand-ins for pnpm, gh and wrangler, then each scaffold against the brain standard.
#
# Usage: ./packs/app-cloudflare/tests/app-cloudflare.sh
#
# `pnpm`, `gh` and `wrangler` are stubs that log their calls: the scaffold writes its files with no network, so the
# pnpm log must stay empty. git is real; gitleaks is whatever is installed. Nothing here installs a package, runs
# wrangler or reaches Cloudflare.
#
# Cases: (1) with the pack off, each target exits 5 and says `claude-computer pack add app-cloudflare`, and makes
# nothing · (2) with it on, per target: the files, no placeholder, no Next.js or OpenNext, package.json (Biome and
# wrangler installed, `lint` calls Biome, Playwright pinned to setup-tools.sh), wrangler.jsonc parses and has its
# bindings, the health route's source names the bindings and secrets it requires, errors are off without
# SENTRY_DSN, the justfile has dev/test/lint/deploy/smoke and `deploy` starts with the CI gate · (3) `deploy`
# refuses when the gate fails, before any build or wrangler call · (4) the workflow parses, the code jobs wait for
# changes · (5) brains-audit finds nothing · (6) Biome passes on the scaffold, when biome is installed · (7) the
# health logic, run by node itself, names what is missing and answers 503 · (8) https-check's usage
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
command -v python3 > /dev/null || { echo "python3 is required" >&2; exit 1; }
HAVE_RUBY=0; command -v ruby > /dev/null && HAVE_RUBY=1
HAVE_JUST=0; command -v just > /dev/null && HAVE_JUST=1
HAVE_BIOME=0; command -v biome > /dev/null && HAVE_BIOME=1
HAVE_NODE=0
if command -v node > /dev/null && [ "$(node -p 'process.versions.node.split(".")[0] * 1000 + +process.versions.node.split(".")[1]' 2> /dev/null || echo 0)" -ge 22006 ]; then HAVE_NODE=1; fi

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-app-cf-test.XXXXXX")" && pwd -P)"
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
for t in pnpm gh wrangler; do
  printf '#!/usr/bin/env bash\necho "%s $*" >> "$STUB_LOG"\nexit 0\n' "$t" > "$STUBS/$t"
done
chmod +x "$STUBS"/*
PATH="$STUBS:$ROOT/bin:$PATH"

OUT="$WORK/out.txt"
ERR="$WORK/err.txt"
run() { "$@" > "$OUT" 2> "$ERR"; }

PW="$(sed -n 's/^PLAYWRIGHT_VERSION="\([^"]*\)".*/\1/p' "$ROOT/setup-tools.sh")"

CHECK_YAML="$WORK/check.rb"
cat > "$CHECK_YAML" << 'EOF'
require 'yaml'
d = YAML.load_file(ARGV[0])
jobs = d['jobs'] or abort 'no jobs'
abort 'no changes job' unless jobs['changes']
abort 'no docs job' unless jobs['docs']
abort 'the docs job must run every time' if jobs['docs'].key?('needs') || jobs['docs'].key?('if')
code = jobs.reject { |k, _| %w[changes docs].include?(k) }
abort 'no code job' if code.empty?
code.each do |k, j|
  abort "#{k} is not gated on changes" unless j['needs'] == 'changes' && j['if'].to_s.include?("needs.changes.outputs.code == 'true'")
end
puts 'ok'
EOF

# ---------------------------------------------------------------- (1) the pack is off
banner "(off) the pack is not turned on"
for t in web ssr site; do
  run new-app "$t" "off-$t" --dir "$WORK/off" --no-remote
  is "$?" "5" "new-app $t exits 5"
  says "$ERR" "claude-computer pack add app-cloudflare"
  hasnt "$WORK/off" "off-$t"
done
printf '# enabled = ["app-cloudflare"] in a comment is not on\nenabled = ["research"]\n' > "$CC_HOME/packs.toml"
run new-app web off-comment --dir "$WORK/off" --no-remote
is "$?" "5" "another pack on, and the name only in a comment, is still off"

# ---------------------------------------------------------------- (2..7) one target
TOML="$CC_HOME/brains.toml"
: > "$TOML"
printf '# the pack, turned on\nenabled = [\n  "research",\n  "app-cloudflare",\n]\n' > "$CC_HOME/packs.toml"

# strip the // comment lines of a wrangler.jsonc and print it as JSON
wrangler_json() { python3 -c 'import json,sys; print(json.dumps(json.loads("".join(l for l in open(sys.argv[1]) if not l.lstrip().startswith("//")))))' "$1"; }

target() {
  t="$1"
  name="demo-$t"
  CASE="$WORK/case-$t"
  mkdir -p "$CASE"
  banner "($t) new-app $t $name"
  run new-app "$t" "$name" --dir "$CASE" --no-remote
  is "$?" "0" "new-app exits 0 ($(head -c 300 "$ERR" | tr '\n' ' '))"
  d="$CASE/$name"
  is "$(tail -1 "$OUT")" "$d" "prints the folder"

  for f in README.md CLAUDE.md TASKS.md DECISIONS.md .gitignore .editorconfig justfile package.json biome.json \
    wrangler.jsonc vitest.config.ts playwright.config.ts e2e/smoke.spec.ts test/health.test.ts \
    .githooks/pre-commit .github/workflows/ci.yml .github/ci/ci-changes.sh .github/ci/ci-green.sh; do
    has "$d" "$f"
  done
  left="$(grep -rIl -e '__NAME__' -e '__PKG__' -e '__CI_' -e '__PLAYWRIGHT_VERSION__' "$d" --exclude-dir=node_modules --exclude-dir=.git 2> /dev/null | tr '\n' ' ')"
  is "$left" "" "no placeholder is left"
  is "$(grep -rIli -e 'opennext' -e 'next\.js' -e 'create-next-app' -e 'open-next' "$d" --exclude-dir=.git 2> /dev/null | tr '\n' ' ')" "" "no Next.js or OpenNext anywhere"
  is "$(git -C "$d" status --porcelain | wc -l | tr -d ' ')" "0" "everything is committed"
  is "$(git -C "$d" config --get core.hooksPath)" ".githooks" "core.hooksPath names .githooks"
  is "$(wc -l < "$STUB_LOG" | tr -d ' ')" "0" "no pnpm, gh or wrangler call: the scaffold needs no network"
  cmp -s "$d/.github/ci/ci-green.sh" "$ROOT/lib/ci/ci-green.sh" && ok "ci-green.sh is identical to lib/ci/" || bad "ci-green.sh differs from lib/ci/"
  cmp -s "$d/.github/ci/ci-changes.sh" "$ROOT/lib/ci/ci-changes.sh" && ok "ci-changes.sh is identical to lib/ci/" || bad "ci-changes.sh differs from lib/ci/"
  [ -x "$d/.github/ci/ci-green.sh" ] && ok "ci-green.sh is executable" || bad "ci-green.sh is not executable"

  # package.json: Biome and wrangler are installed by the project, and lint calls Biome
  is "$(jq -r '.scripts.lint' "$d/package.json")" "biome check ." "package.json: lint is biome check ."
  is "$(jq -r '.devDependencies["@biomejs/biome"] != null and .devDependencies.wrangler != null and .devDependencies.vitest != null' "$d/package.json")" "true" "package.json: biome, wrangler and vitest are dev dependencies"
  is "$(jq -r '.devDependencies["@playwright/test"]' "$d/package.json")" "$PW" "package.json: Playwright is setup-tools.sh's version"
  is "$(jq -r '.dependencies["@sentry/cloudflare"] != null or .dependencies["@astrojs/cloudflare"] != null' "$d/package.json")" "true" "package.json: the Cloudflare packages are dependencies"

  # wrangler.jsonc
  wj="$(wrangler_json "$d/wrangler.jsonc" 2> "$WORK/wj.err")"
  is "$(printf '%s' "$wj" | jq -r '.name' 2> /dev/null)" "$name" "wrangler.jsonc parses and names the Worker"
  is "$(printf '%s' "$wj" | jq -r '.compatibility_date != null' 2> /dev/null)" "true" "wrangler.jsonc has a compatibility date"
  case "$t" in
    web | ssr)
      is "$(printf '%s' "$wj" | jq -r '.d1_databases[0].binding + " " + .d1_databases[0].migrations_dir' 2> /dev/null)" "DB drizzle" "wrangler.jsonc binds D1 as DB with migrations in drizzle/"
      has "$d" "drizzle.config.ts"
      has "$d" "drizzle/.gitkeep" ;;
    site)
      is "$(printf '%s' "$wj" | jq -r '.assets.binding' 2> /dev/null)" "ASSETS" "wrangler.jsonc has the assets binding" ;;
  esac

  # the health route's source names what it requires; errors are off without a DSN
  case "$t" in
    web) hf="$d/src/worker/health.ts"; sf="$d/src/worker/sentry.ts"; route="$d/src/worker/index.ts"; path="/api/health" ;;
    ssr) hf="$d/src/health.ts"; sf="$d/src/sentry.ts"; route="$d/src/server.ts"; path="/api/health" ;;
    site) hf="$d/src/lib/health.ts"; sf="$d/src/lib/report.ts"; route="$d/src/pages/health.ts"; path="health" ;;
  esac
  says "$hf" "REQUIRED_BINDINGS"
  says "$hf" "REQUIRED_SECRETS"
  says "$hf" "missing"
  says "$hf" "503"
  [ "$t" = site ] || says "$hf" 'REQUIRED_BINDINGS: readonly string[] = ["DB"]'
  if [ "$t" = site ]; then says "$route" "health"; else says "$route" "$path"; fi
  says "$sf" "SENTRY_DSN"
  says "$d/CLAUDE.md" "SENTRY_DSN"

  # the optional mail helper (web and ssr): off until the send_email binding is configured, so wrangler.jsonc
  # only mentions it in a comment and the health route requires nothing for it
  if [ "$t" != site ]; then
    case "$t" in web) mf="$d/src/worker/mail.ts" ;; ssr) mf="$d/src/mail.ts" ;; esac
    has "$d" "test/mail.test.ts"
    says "$mf" "send_email"
    says "$d/CLAUDE.md" "send_email"
    says "$d/wrangler.jsonc" '//   "send_email"'
    lacks "$hf" "EMAIL"
    is "$(sed 's#^[[:space:]]*//.*##' "$d/wrangler.jsonc" | grep -c 'send_email')" "0" "$t: the send_email binding is commented out until you opt in"
  fi

  # the justfile
  lacks "$d/justfile" "ci-green.sh --clean --skip"
  is "$(awk '/^deploy:/ {getline; sub(/^ +/, ""); print; exit}' "$d/justfile")" ".github/ci/ci-green.sh --clean" "just deploy starts with the CI gate"
  grep -q 'wrangler deploy' "$d/justfile" && ok "just deploy runs wrangler deploy" || bad "no wrangler deploy in the justfile"
  is "$(awk '/^deploy:/ {f=1; next} f && /^[^ \t]/ {exit} f && NF {l=$0} END {sub(/^ +/, "", l); print l}' "$d/justfile")" "just smoke" "just deploy ends with smoke"
  if [ "$HAVE_JUST" -eq 1 ]; then
    just --justfile "$d/justfile" --summary > "$OUT" 2>&1 && ok "the justfile parses" || bad "the justfile does not parse: $(head -c 300 "$OUT")"
    for r in setup dev run test lint e2e deploy smoke; do grep -qw "$r" "$OUT" && ok "just $r" || bad "no just $r recipe"; done
  else
    printf '    skip the justfile checks: no just\n'
  fi

  # deploy refuses when the gate fails: swap in a gate that fails, and nothing after it may run
  if [ "$HAVE_JUST" -eq 1 ]; then
    cp "$d/.github/ci/ci-green.sh" "$WORK/ci-green.orig"
    printf '#!/usr/bin/env bash\necho "ci-green: CI is not green on this commit" >&2\nexit 1\n' > "$d/.github/ci/ci-green.sh"
    : > "$STUB_LOG"
    (cd "$d" && just deploy > "$OUT" 2> "$ERR")
    rc=$?
    [ "$rc" -ne 0 ] && ok "just deploy refuses (exit $rc) when CI is not green" || bad "just deploy went ahead with CI not green"
    says "$ERR" "CI is not green on this commit"
    is "$(wc -l < "$STUB_LOG" | tr -d ' ')" "0" "nothing was built, migrated or deployed"
    cp "$WORK/ci-green.orig" "$d/.github/ci/ci-green.sh"
  fi

  # the workflow
  ci="$d/.github/workflows/ci.yml"
  says "$ci" "workflow_dispatch:"
  says "$ci" "schedule:"
  says "$ci" ".github/ci/ci-changes.sh"
  says "$ci" "pnpm lint"
  says "$ci" "pnpm test"
  says "$ci" "pnpm build"
  says "$ci" "playwright test"
  if [ "$HAVE_RUBY" -eq 1 ]; then
    is "$(ruby "$CHECK_YAML" "$ci" 2>&1)" "ok" "the workflow parses; the code jobs wait for changes, docs does not"
  else
    printf '    skip the workflow structure check: no ruby\n'
  fi

  # pnpm 10+ runs no install scripts it was not told to: without this, esbuild and workerd never fetch their binaries
  # and `vite dev` has no workerd (found by a real install, 2026-11-30)
  for b in esbuild workerd sharp; do grep -q "^  $b: true" "$d/pnpm-workspace.yaml" 2> /dev/null && ok "pnpm may build $b" || bad "pnpm-workspace.yaml does not allow $b to build"; done

  # the standard, as brains-audit reads it
  printf '[[brain]]\nname = "%s"\npath = "%s"\n\n' "$name" "$d" >> "$TOML"
  json="$(brains-audit "$name" --json 2> "$WORK/audit.err")"
  is "$(printf '%s' "$json" | jq -c '.[0].kinds' 2> /dev/null)" '["every","code"]' "brains-audit sees a code brain"
  is "$(printf '%s' "$json" | jq -c '.[0].findings' 2> /dev/null)" '[]' "brains-audit: no findings"
  is "$(printf '%s' "$json" | jq -c '.[0].not_checked' 2> /dev/null)" '[]' "brains-audit: nothing unchecked"
  is "$(printf '%s' "$json" | jq -c '.[0].checks["fast-ci"].state' 2> /dev/null)" '"pass"' "brains-audit: fast CI passes"

  # Biome on the scaffold, as `pnpm lint` will run it
  if [ "$HAVE_BIOME" -eq 1 ]; then
    (cd "$d" && biome check .) > "$OUT" 2>&1 && ok "biome check passes on the scaffold" || bad "biome check fails: $(head -c 600 "$OUT")"
  else
    printf '    skip biome: not installed\n'
  fi
}

target web
target ssr
target site

# ---------------------------------------------------------------- (7) the health logic, run by node
banner "(logic) the health route's code, run by node"
if [ "$HAVE_NODE" -eq 1 ]; then
  node_run() { node --no-warnings --experimental-strip-types "$@" 2>&1; }
  for t in web ssr; do
    d="$WORK/case-$t/demo-$t"
    case "$t" in web) h="$d/src/worker/health.ts"; s="$d/src/worker/sentry.ts" ;; ssr) h="$d/src/health.ts"; s="$d/src/sentry.ts" ;; esac
    out="$(node_run -e '
      const { health } = await import(process.argv[1]);
      const { sentryOptions } = await import(process.argv[2]);
      const miss = await health({});
      const fine = await health({ DB: { prepare: () => ({ first: async () => ({ ok: 1 }) }) }, GIT_SHA: "abc" });
      const down = await health({ DB: { prepare: () => ({ first: async () => { throw new Error("x"); } }) } });
      const sec = await health({ DB: {} }, { bindings: ["DB"], secrets: ["TOKEN"] });
      console.log(JSON.stringify([miss.status, miss.body.missing, fine.status, fine.body.version, down.status, down.body.db, sec.body.missing, sentryOptions({}).dsn ?? "off", sentryOptions({ SENTRY_DSN: "https://k@t.example/1" }).dsn]));
    ' --input-type=module "$h" "$s")"
    is "$out" '[503,["DB"],200,"abc",503,"error",["TOKEN"],"off","https://k@t.example/1"]' "$t: missing is named and 503, ok is 200, a down database is 503, a secret is named, errors are off without a DSN"
  done
  # the mail helper is off with no binding, and sends text and html from MAIL_FROM with one
  for t in web ssr; do
    d="$WORK/case-$t/demo-$t"
    case "$t" in web) m="$d/src/worker/mail.ts" ;; ssr) m="$d/src/mail.ts" ;; esac
    out="$(node_run -e '
      const { mailConfigured, sendMail, MailNotConfigured } = await import(process.argv[1]);
      const sent = [];
      const env = { EMAIL: { send: async (m) => { sent.push(m); return { messageId: "id" }; } }, MAIL_FROM: "a@send.example.com" };
      let off = "no";
      try { await sendMail({}, { to: "x@example.com", subject: "s", text: "t" }); } catch (e) { off = e instanceof MailNotConfigured ? "off" : "other"; }
      const r = await sendMail(env, { to: "x@example.com", subject: "s", text: "t", html: "<p>t</p>" });
      console.log(JSON.stringify([mailConfigured({}), mailConfigured(env), off, r.messageId, sent[0].from, sent[0].text, sent[0].html]));
    ' --input-type=module "$m")"
    is "$out" '[false,true,"off","id","a@send.example.com","t","<p>t</p>"]' "$t: the mail helper is off without a binding and sends text and html from MAIL_FROM with one"
  done
  d="$WORK/case-site/demo-site"
  out="$(node_run -e '
    const { health } = await import(process.argv[1]);
    const { parseDsn } = await import(process.argv[2]);
    const a = health({});
    const b = health({}, { bindings: ["KV"], secrets: ["KEY"] });
    console.log(JSON.stringify([a.status, a.body.ok, b.status, b.body.missing, parseDsn(undefined), parseDsn("https://k@t.example/7").endpoint]));
  ' --input-type=module "$d/src/lib/health.ts" "$d/src/lib/report.ts")"
  is "$out" '[200,true,503,["KV","KEY"],null,"https://t.example/api/7/envelope/"]' "site: ok with nothing required, a missing binding and secret are named with 503, errors are off without a DSN"
else
  printf '    skip: node 22.6 or newer is needed to run TypeScript\n'
fi

# ---------------------------------------------------------------- (8) https-check
banner "(https-check) usage"
run "$ROOT/packs/app-cloudflare/bin/https-check" --help
is "$?" "0" "https-check --help exits 0"
run "$ROOT/packs/app-cloudflare/bin/https-check"
is "$?" "2" "no domain is a usage error"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
