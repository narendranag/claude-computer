#!/usr/bin/env bash
# tests/setup.sh — drive `claude-computer setup` against a throwaway product, data folder, HOME, instance and
# Claude settings, with stubs for gh, claude and scutil, and the real age and sops on throwaway keys.
#
# Usage: ./tests/setup.sh           (KEEP=1 leaves the temporary folder, read-only releases and all, for a look)
#
# The "product" is a copy of this checkout (bin/, lib/, templates/, settings/, claude/, dotfiles/, the
# marketplace) made into a git repo with one release tag, installed with `claude-computer install`; only
# map-check is a stub, so the Mac running this is not probed. Every case gets its own HOME and instance
# folder. `gh repo create` makes a local bare repo; no case reaches GitHub, the real HOME, a real instance,
# ~/.claude or the real age key (SOPS_AGE_KEY_FILE is pointed into each throwaway HOME).
#
# Cases: (1) a fresh non-interactive run: the instance, its first commit, instance.toml filled, the private
# remote made and pushed, the machine file, the age key and store, dotfiles linked (an existing .zshrc moved
# to .backup-<date>, an existing .gitconfig kept), settings built, the plugin installed, map-check and doctor
# ran, brains suggested and none added, the human steps listed · (2) the same again changes nothing · (3)
# --json shape · (4) a CC_HOME that is not a 1.0 instance is refused and left alone · (5) an existing
# instance is adopted · (6) your repo already on GitHub is cloned (a second Mac) · (7) a public remote is
# refused, for an adopted instance and for --repo · (8) gh signed out is "needs you" and the instance
# stays local · (9) --no-dotfiles, --no-remote · (10) a link made by an earlier run is left alone · (11)
# the brains offered one by one in a terminal · (12) the product not installed
#
# Exit codes: 0 every case passed · 1 a case failed · 3 a needed tool is missing
#
# bash 3.2: no associative arrays, no mapfile.
# SC2015: `ok` and `bad` never fail, so A && ok || bad is if-then-else here.
# shellcheck disable=SC2015
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
for t in uv jq git tar age-keygen sops; do command -v "$t" > /dev/null || { echo "tests/setup.sh: needs $t" >&2; exit 3; }; done

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-setup-test.XXXXXX")" && pwd -P)"
# Releases are read-only on purpose; make them writable again before removing them.
trap '[ -n "${KEEP:-}" ] || { chmod -R u+w "$WORK" 2> /dev/null; rm -rf "$WORK"; }' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
check_exit() { if [ "$1" = "$2" ]; then ok "exit $2"; else bad "exit: want $1, got $2 ($(tail -n 4 "$WORK/err" "$WORK/out" 2> /dev/null | tr '\n' '|'))"; fi; }
says()  { if grep -qF -- "$1" "$WORK/out" "$WORK/err"; then ok "says: $1"; else bad "no '$1' in the output"; fi; }
silent() { if grep -qF -- "$1" "$WORK/out" "$WORK/err"; then bad "says '$1'"; else ok "silent on: $1"; fi; }
is() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
step() { jq -r --arg n "$1" '.steps[] | select(.name == $n) | .status' "$WORK/out"; } # after a --json run
banner() { printf '\n%s\n' "== $1"; }

# ------------------------------------------------------------------ stubs
STUBS="$WORK/stubs"
GH="$WORK/gh-state"
mkdir -p "$STUBS" "$GH/remotes/tester" "$GH/vis"
touch "$GH/signed_in"
cat > "$STUBS/scutil" <<'EOF'
#!/bin/sh
echo testmac
EOF
# gh: signed in when $GH_STATE/signed_in exists; a repo "exists" when $GH_STATE/vis/<owner>__<name> does, holding its visibility.
cat > "$STUBS/gh" <<'EOF'
#!/bin/sh
echo "$*" >> "$GH_STATE/log"
vis() { echo "$GH_STATE/vis/$(echo "$1" | tr / _ | sed 's/_/__/')"; }
case "$1 $2" in
  "auth status") [ -f "$GH_STATE/signed_in" ] || { echo "not logged in" >&2; exit 1; } ;;
  "api user") echo tester ;;
  "repo view") [ -f "$(vis "$3")" ] || { echo "not found" >&2; exit 1; }; cat "$(vis "$3")" ;;
  "repo create")
    slug="$3"; [ -f "$(vis "$slug")" ] && { echo "exists" >&2; exit 1; }
    shift 3; src=""; while [ $# -gt 0 ]; do case "$1" in --source) src="$2"; shift ;; esac; shift; done
    bare="$GH_STATE/remotes/$slug.git"; mkdir -p "$(dirname "$bare")"
    git init -q --bare -b main "$bare"
    git -C "$src" remote add origin "$bare"
    echo PRIVATE > "$(vis "$slug")" ;;
  "repo clone") git clone -q "$GH_STATE/remotes/$3.git" "$4" ;;
  *) echo "gh stub: unexpected: $*" >&2; exit 2 ;;
esac
EOF
# claude: fakes the marketplace and plugin state in $STUB_STATE, as tests/claude-computer.sh does.
cat > "$STUBS/claude" <<'EOF'
#!/bin/sh
echo "$*" >> "$STUB_STATE/log"
[ "$1" = plugin ] || exit 2
sub="$2"; shift 2
version() { jq -r .version "$(cat "$STUB_STATE/mkt")/claude/.claude-plugin/plugin.json"; }
case "$sub" in
  marketplace)
    case "$1" in
      list) if [ -f "$STUB_STATE/mkt" ]; then printf '[{"name":"operator","path":"%s"}]\n' "$(cat "$STUB_STATE/mkt")"; else echo '[]'; fi ;;
      add) printf '%s\n' "$2" > "$STUB_STATE/mkt" ;;
      update) [ -f "$STUB_STATE/mkt" ] || exit 1 ;;
    esac ;;
  install) [ -f "$STUB_STATE/mkt" ] || exit 1; version > "$STUB_STATE/version" ;;
  update) [ -f "$STUB_STATE/version" ] || exit 1; version > "$STUB_STATE/version" ;;
  list) if [ -f "$STUB_STATE/version" ]; then printf '[{"id":"operator@operator","version":"%s","scope":"user"}]\n' "$(cat "$STUB_STATE/version")"; else echo '[]'; fi ;;
esac
EOF
chmod +x "$STUBS/scutil" "$STUBS/gh" "$STUBS/claude"
export GH_STATE="$GH"

# ------------------------------------------------------------------ a product, installed
PROD="$WORK/product"
mkdir -p "$PROD"
for d in bin lib templates settings claude dotfiles .claude-plugin; do cp -R "$ROOT/$d" "$PROD/"; done
printf '#!/bin/sh\necho "map-check stub ran for $*"\necho "[stub] no drift; security ok"\n' > "$PROD/bin/map-check"
chmod +x "$PROD/bin/map-check"
printf 'https://example.invalid/claude-computer.git\n' > "$PROD/UPSTREAM"
printf '# Changelog\n\n## [Unreleased]\n\n## [1.0.0-test1] — 2026-01-01\n\n- the first release\n' > "$PROD/CHANGELOG.md"
printf 'v1.0.0-test1\n' > "$PROD/.template-version"
jq '.version = "1.0.0-test1"' "$PROD/claude/.claude-plugin/plugin.json" > "$WORK/pj" && cp "$WORK/pj" "$PROD/claude/.claude-plugin/plugin.json"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com GIT_CONFIG_NOSYSTEM=1
git -C "$PROD" init -q -b main && git -C "$PROD" add -A && git -C "$PROD" commit -q -m release && git -C "$PROD" tag v1.0.0-test1

export CC_DATA="$WORK/data"
DATA="$CC_DATA"
BASEPATH="$PATH"

# fresh <name> — a new HOME, instance folder, Claude settings folder and stub state; a clean environment.
fresh() {
  export HOME="$WORK/home-$1" CC_HOME="$WORK/inst-$1" CLAUDE_CONFIG_DIR="$WORK/home-$1/.claude"
  export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/keys.txt" STUB_STATE="$WORK/home-$1/stub"
  unset CC_PRODUCT CC_SECRETS_FILE CC_ALLOW_PUBLIC_REPO XDG_DATA_HOME GIT_ALLOW_PROTOCOL
  mkdir -p "$HOME" "$STUB_STATE" "$CLAUDE_CONFIG_DIR"
  # git settings by environment, not `git config --global`, which would write the HOME's own ~/.gitconfig.
  # "https://github.com/" is answered from the stub's local repos, so nothing here can reach GitHub.
  export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=init.defaultBranch GIT_CONFIG_VALUE_0=main
  export GIT_CONFIG_KEY_1="url.$GH/remotes/.insteadOf" GIT_CONFIG_VALUE_1=https://github.com/ GIT_TERMINAL_PROMPT=0
  export PATH="$STUBS:$CC_HOME/bin:$DATA/bin:$BASEPATH"
}
run() { "$@" > "$WORK/out" 2> "$WORK/err" < /dev/null; }
setup() { run "$DATA/bin/claude-computer" setup "$@"; }

banner "(0) install the product into the throwaway data folder"
fresh one
run "$PROD/bin/claude-computer" install --source "$PROD"; check_exit 0 $?
[ -L "$DATA/current" ] && ok "current is a link" || bad "no current link"

# ------------------------------------------------------------------ (1) a fresh run
banner "(1) a fresh non-interactive run"
mkdir -p "$HOME/work/proj" "$HOME/work/other/deep/deeper/four" "$HOME/Library/x" "$HOME/.hidden" "$HOME/node_modules/q"
for d in work/proj Library/x .hidden node_modules/q work/other/deep/deeper/four; do echo "# brain" > "$HOME/$d/CLAUDE.md"; done
echo "mine" > "$HOME/.zshrc"
echo "[user]" > "$HOME/.gitconfig"
setup --non-interactive; check_exit 0 $?
says "claude-computer setup"
for s in host instance remote map secrets dotfiles settings plugin protection map-check brains commit doctor; do
  grep -qE "^  (done|skipped|needs you|failed) +$s " "$WORK/out" && ok "step: $s" || bad "no step line for $s"
done
silent "failed"
[ -f "$CC_HOME/instance.toml" ] && ok "instance.toml" || bad "no instance.toml"
grep -q '^schema = 1$' "$CC_HOME/instance.toml" && ok "the instance marker" || bad "no marker"
grep -q '^host = "testmac"$' "$CC_HOME/instance.toml" && grep -q '^github = "tester"$' "$CC_HOME/instance.toml" && grep -qE '^created = "[0-9]{4}-[0-9]{2}-[0-9]{2}"$' "$CC_HOME/instance.toml" && ok "instance.toml filled: host, github, created" || bad "instance.toml not filled"
[ -w "$CC_HOME/instance.toml" ] && ok "copied files are writable (the release is read-only)" || bad "instance files not 644"
[ -f "$CC_HOME/brains.toml" ] && [ -f "$CC_HOME/packs.toml" ] && [ -f "$CC_HOME/secrets/secrets.example.yaml" ] && ok "the rest of the skeleton" || bad "skeleton incomplete"
CI="$CC_HOME/.github/workflows/ci.yml"
[ -f "$CI" ] && grep -q 'lib/ci/ci-changes.sh' "$CI" && grep -q 'CC_PRODUCT' "$CI" && ok "the instance's CI is there: fast CI against the product" || bad "no instance CI at .github/workflows/ci.yml"
grep -q '^  PRODUCT_REPO: ""$' "$CI" && ok "an UPSTREAM that is not on GitHub leaves PRODUCT_REPO for the repository variable" || bad "PRODUCT_REPO was filled from a non-GitHub UPSTREAM"
LOG="$(git -C "$CC_HOME" log --format=%s)"
case "$LOG" in *"[testmac] setup: the instance"*) ok "first commit" ;; *) bad "no first commit" ;; esac
is "$(git -C "$CC_HOME" status --porcelain | wc -l | tr -d ' ')" 0 "the instance is clean after setup"
is "$(git -C "$CC_HOME" config --get core.hooksPath)" ".githooks" "the instance's git runs the hooks in .githooks"
[ -x "$CC_HOME/.githooks/pre-commit" ] && grep -q gitleaks "$CC_HOME/.githooks/pre-commit" && ok "the pre-commit hook is there, executable, and scans with gitleaks" || bad "no executable gitleaks hook"
mkdir -p "$WORK/nopath"
env PATH="$WORK/nopath" /bin/bash "$CC_HOME/.githooks/pre-commit" > "$WORK/hook.out" 2>&1; is "$?" 0 "no gitleaks: the hook lets the commit through"
grep -q "not scanned" "$WORK/hook.out" && ok "and says the commit was not scanned" || bad "the hook said nothing: $(cat "$WORK/hook.out")"
is "$(git -C "$CC_HOME" remote get-url origin)" "$GH/remotes/tester/claude-computer.git" "origin is the new repo"
is "$(git -C "$CC_HOME" rev-parse HEAD)" "$(git -C "$GH/remotes/tester/claude-computer.git" rev-parse main)" "everything is pushed"
grep -q 'repo create tester/claude-computer --private' "$GH/log" && ok "gh repo create <login>/claude-computer --private" || bad "no private create"
[ -f "$CC_HOME/machines/testmac.md" ] && ok "machines/testmac.md" || bad "no machine file"
grep -q '^host: testmac$' "$CC_HOME/machines/testmac.md" && grep -qE '^os: .+' "$CC_HOME/machines/testmac.md" && ok "machine file probed" || bad "machine file not filled"
grep -qE '^age_recipient: age1[a-z0-9]+' "$CC_HOME/machines/testmac.md" && ok "age_recipient recorded" || bad "no age_recipient"
[ -f "$SOPS_AGE_KEY_FILE" ] && [ -f "$CC_HOME/secrets/secrets.yaml" ] && [ -f "$CC_HOME/.sops.yaml" ] && ok "age key, store and .sops.yaml" || bad "secrets not initialised"
case "$SOPS_AGE_KEY_FILE" in "$WORK"/*) ok "the key is in the throwaway HOME" ;; *) bad "key outside the sandbox: $SOPS_AGE_KEY_FILE" ;; esac
grep -q 'no drift' "$WORK/out" && ok "map-check's result is reported" || bad "map-check not reported"
# dotfiles
DATE="$(date +%Y%m%d)"
[ -L "$HOME/.zshrc" ] && [ "$(readlink "$HOME/.zshrc")" = "$DATA/current/dotfiles/zshrc" ] && ok ".zshrc is a link into current/dotfiles" || bad ".zshrc not linked to current"
is "$(cat "$HOME/.zshrc.backup-$DATE")" mine "the old .zshrc moved to .zshrc.backup-$DATE"
[ -L "$HOME/.config/ripgrep/ripgreprc" ] && [ -L "$HOME/.config/herdr/config.toml" ] && [ -L "$HOME/.config/ghostty/config.ghostty" ] && [ -L "$HOME/.gitignore_global" ] && ok "the other dotfiles linked, folders made" || bad "dotfiles missing"
missing=""
for f in "$ROOT"/dotfiles/*; do
  b="$(basename "$f")"; [ "$b" = README.md ] && continue; [ "$b" = gitconfig ] && continue
  grep -q "\"$b\":" "$ROOT/lib/cc_setup.py" || missing="$missing $b"
done
is "$missing" "" "every file in dotfiles/ is in setup's table (gitconfig aside)"
is "$(cat "$HOME/.gitconfig")" "[user]" "an existing ~/.gitconfig is kept"
# settings and plugin
jq -e '.env.CC_HOME == env.CC_HOME and (.enabledPlugins | length) > 0' "$CLAUDE_CONFIG_DIR/settings.json" > /dev/null && ok "settings built with CC_HOME and the plugin enabled" || bad "settings not built"
is "$(cat "$STUB_STATE/version")" "1.0.0-test1" "the plugin installed through the stub"
# brains
grep -q "suggest ~/work/proj" "$WORK/out" && ok "brains: ~/work/proj suggested" || bad "brain not suggested"
silent "Library/x"
silent ".hidden"
silent "node_modules"
silent "four"
is "$(grep -c '^\[\[brain\]\]' "$CC_HOME/brains.toml")" 0 "brains: none added in --non-interactive"
# doctor and the human steps
grep -qE "^  (done|needs you) +doctor +[0-9]+ ok" "$WORK/out" && ok "doctor ran" || bad "doctor did not run"
says "Needs you"
says "secrets backup-key"
says "secrets set"
silent "gh auth login"

# ------------------------------------------------------------------ (2) again, and (3) JSON
banner "(2) the same again changes nothing; (3) --json"
COMMITS="$(git -C "$CC_HOME" rev-list --count HEAD)"
LINKS="$(readlink "$HOME/.zshrc")"
setup --non-interactive --json; check_exit 0 $?
is "$(jq -e '(.steps | length) == 13 and all(.steps[]; has("name") and has("status") and has("detail")) and (.needs_you | type == "array") and (.ok == true)' "$WORK/out" > /dev/null && echo yes)" yes "json: steps[{name,status,detail}], needs_you[], ok"
is "$(step instance)" skipped "instance: skipped (adopted)"
is "$(step remote)" skipped "remote: skipped"
is "$(step map)" skipped "map: skipped"
is "$(step secrets)" skipped "secrets: skipped"
is "$(step dotfiles)" skipped "dotfiles: skipped"
is "$(step settings)" skipped "settings: skipped (already current)"
is "$(step commit)" skipped "commit: skipped"
is "$(jq -r '.steps[] | select(.name == "instance") | .detail' "$WORK/out")" "adopted $CC_HOME, an existing instance" "instance detail"
is "$(git -C "$CC_HOME" rev-list --count HEAD)" "$COMMITS" "no new commits"
is "$(readlink "$HOME/.zshrc")" "$LINKS" "links unchanged"
is "$(find "$HOME" -maxdepth 1 -name '.zshrc.backup-*' | wc -l | tr -d ' ')" 1 "no second backup"
is "$(grep -c 'repo create' "$GH/log")" 1 "gh repo create ran once"
jq -e '.needs_you | map(select(test("backup-key"))) | length == 1' "$WORK/out" > /dev/null && ok "needs_you lists the backup key" || bad "backup key missing from needs_you"
jq -e '.brain_suggestions | any(. == "~/work/proj")' "$WORK/out" > /dev/null && ok "json: brain_suggestions" || bad "no brain_suggestions"
INST_ONE="$CC_HOME"

# ------------------------------------------------------------------ (4) refuse what is not a 1.0 instance
banner "(4) a CC_HOME that is not a 1.0 instance"
fresh clone0x
mkdir -p "$CC_HOME" && git -C "$CC_HOME" init -q && echo "# old fleet brain" > "$CC_HOME/CLAUDE.md" && git -C "$CC_HOME" add -A && git -C "$CC_HOME" commit -q -m old
BEFORE="$(find "$CC_HOME" -path '*/.git' -prune -o -type f -print | sort | tr '\n' ' ')"
setup --non-interactive; check_exit 1 $?
says "not a 1.0 instance"
says "0.x"
is "$(find "$CC_HOME" -path '*/.git' -prune -o -type f -print | sort | tr '\n' ' ')" "$BEFORE" "the folder is untouched"
is "$(git -C "$CC_HOME" log --format=%s)" old "no commit added"
[ ! -e "$HOME/.zshrc" ] && ok "nothing else was changed (no dotfiles)" || bad "dotfiles linked despite the refusal"
fresh badtoml
mkdir -p "$CC_HOME" && printf '[something]\nschema = 1\n' > "$CC_HOME/instance.toml"
setup --non-interactive; check_exit 1 $?
says "not a 1.0 instance"
fresh isfile
: > "$CC_HOME"
setup --non-interactive; check_exit 1 $?
says "not a 1.0 instance"

# ------------------------------------------------------------------ (5) adopt an existing instance
banner "(5) adopt an existing instance"
fresh adopt
cp -R "$INST_ONE" "$CC_HOME"
git clone -q --bare "$INST_ONE" "$WORK/adopt-remote.git"
git -C "$CC_HOME" remote set-url origin "$WORK/adopt-remote.git"
sed -i.bak 's/^host = ".*"/host = "firstmac"/' "$CC_HOME/instance.toml" && rm "$CC_HOME/instance.toml.bak"
# an instance from before the hook: no .githooks, no hooksPath
git -C "$CC_HOME" rm -rq .githooks
git -C "$CC_HOME" config --unset core.hooksPath
git -C "$CC_HOME" commit -q -am "first mac" --allow-empty
setup --non-interactive --json; check_exit 0 $?
is "$(step instance)" skipped "adopted, not remade"
jq -e '.steps[] | select(.name == "instance") | .detail | contains("secret scan")' "$WORK/out" > /dev/null && ok "and the detail says the secret scan was put on" || bad "no secret-scan note"
is "$(git -C "$CC_HOME" config --get core.hooksPath)" ".githooks" "adopting sets core.hooksPath"
[ -x "$CC_HOME/.githooks/pre-commit" ] && ok "adopting restores the hook, executable" || bad "no hook after adopting"
setup --non-interactive --json; check_exit 0 $?
is "$(step instance)" skipped "adopted again: nothing to change"
is "$(git -C "$CC_HOME" config --get core.hooksPath)" ".githooks" "hooksPath is unchanged on a second run"
git -C "$CC_HOME" config --unset core.hooksPath
setup --non-interactive --json; check_exit 0 $?
is "$(git -C "$CC_HOME" config --get core.hooksPath)" ".githooks" "a missing hooksPath is set again"
echo "# mine" >> "$CC_HOME/.githooks/pre-commit"
setup --non-interactive --json; check_exit 0 $?
tail -n 1 "$CC_HOME/.githooks/pre-commit" | grep -q '^# mine$' && ok "a hook you changed is never overwritten" || bad "the hook was overwritten"
grep -q '^host = "firstmac"$' "$CC_HOME/instance.toml" && ok "instance.toml kept as it was" || bad "instance.toml rewritten"
is "$(step secrets)" needs\ you "secrets: a new key on this Mac, not yet admitted (the store is not encrypted to it)"
jq -e '.needs_you | map(select(test("secrets admit testmac"))) | length == 1' "$WORK/out" > /dev/null && ok "needs_you: secrets admit testmac" || bad "no admit item"
[ -f "$CC_HOME/machines/testmac.md" ] && ok "machine file kept" || bad "machine file gone"

# ------------------------------------------------------------------ (6) your repo is already on GitHub: a second Mac
banner "(6) your instance repo exists: clone it"
fresh second
setup --non-interactive; check_exit 0 $?
says "cloned your instance from tester/claude-computer"
is "$(git -C "$CC_HOME" config --get core.hooksPath)" ".githooks" "a cloned instance gets core.hooksPath too"
[ -f "$CC_HOME/instance.toml" ] && [ -d "$CC_HOME/.git" ] && ok "the clone is the instance" || bad "not cloned"
grep -q '^host = "testmac"$' "$CC_HOME/instance.toml" && ok "instance.toml as the first Mac left it" || bad "instance.toml changed"
is "$(grep -c 'repo create' "$GH/log")" 1 "no second repo create"

# ------------------------------------------------------------------ (7) a public remote
banner "(7) a public remote is refused"
echo PUBLIC > "$GH/vis/tester__pub"
# git rewrites https://github.com/ to the stub's folder (see fresh); here the real URL must show
fresh public
unset GIT_CONFIG_COUNT
export GIT_ALLOW_PROTOCOL=file
cp -R "$INST_ONE" "$CC_HOME"
git -C "$CC_HOME" remote set-url origin "https://github.com/tester/pub.git"
setup --non-interactive; check_exit 1 $?
says "PUBLIC"
[ ! -e "$HOME/.zshrc" ] && ok "stopped before linking anything" || bad "went on past a public remote"
fresh public2
setup --non-interactive --repo tester/pub; check_exit 1 $?
says "PUBLIC"
[ ! -e "$CC_HOME" ] && ok "no instance made for a public repo" || bad "instance made"
# a repo that cannot be read is not guessed at
fresh unreadable
unset GIT_CONFIG_COUNT
export GIT_ALLOW_PROTOCOL=file
cp -R "$INST_ONE" "$CC_HOME"
git -C "$CC_HOME" remote set-url origin "https://github.com/tester/unknown.git"
setup --non-interactive --json; check_exit 1 $? # the pull of secrets init cannot reach it either: https is blocked here
is "$(step remote)" needs\ you "an unreadable repo is needs you, not pushed"
unset GIT_ALLOW_PROTOCOL

# ------------------------------------------------------------------ (8) gh signed out
banner "(8) gh signed out"
rm "$GH/signed_in"
fresh signedout
# no git identity anywhere: setup gives the instance its own, from the Mac's name
run env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL -u GIT_COMMITTER_NAME -u GIT_COMMITTER_EMAIL "$DATA/bin/claude-computer" setup --non-interactive --json; check_exit 0 $?
is "$(git -C "$CC_HOME" log --format=%ae | sort -u)" "testmac@localhost" "committed under an identity of its own when git has none"
is "$(step instance)" "done" "the instance is still made"
is "$(step remote)" needs\ you "remote: needs you"
jq -e '.needs_you | map(select(test("gh auth login"))) | length == 1' "$WORK/out" > /dev/null && ok "needs_you: gh auth login" || bad "no gh auth login item"
git -C "$CC_HOME" remote get-url origin > /dev/null 2>&1 && bad "a remote was set" || ok "no remote"
is "$(git -C "$CC_HOME" status --porcelain | wc -l | tr -d ' ')" 0 "committed anyway"
grep -q '^github = ""$' "$CC_HOME/instance.toml" && ok "no login to fill" || bad "github filled without a login"
touch "$GH/signed_in"

# ------------------------------------------------------------------ (9) --no-dotfiles and --no-remote
banner "(9) --no-dotfiles, --no-remote"
fresh flags
echo mine > "$HOME/.zshrc"
setup --non-interactive --no-dotfiles --no-remote --json; check_exit 0 $?
is "$(step dotfiles)" skipped "dotfiles: skipped"
is "$(step remote)" skipped "remote: skipped"
is "$(cat "$HOME/.zshrc")" mine "the old .zshrc untouched"
[ ! -e "$HOME/.config/ripgrep" ] && ok "no other dotfile touched" || bad "dotfiles linked"
git -C "$CC_HOME" remote get-url origin > /dev/null 2>&1 && bad "a remote was set" || ok "no remote"
is "$(git -C "$CC_HOME" status --porcelain | wc -l | tr -d ' ')" 0 "committed, nothing to push"
grep -q 'repo create tester/claude-computer' "$GH/log" && [ "$(grep -c 'repo create' "$GH/log")" = 1 ] && ok "gh was not asked to create anything" || bad "gh repo create ran"

# ------------------------------------------------------------------ (10) a link made earlier, a different file already there
banner "(10) links already right are left alone; a wrong link is moved"
fresh links
mkdir -p "$HOME/.config"
ln -s /nonexistent/elsewhere "$HOME/.zshenv"
setup --non-interactive --no-remote; check_exit 0 $?
[ -L "$HOME/.zshenv.backup-$DATE" ] && [ "$(readlink "$HOME/.zshenv.backup-$DATE")" = /nonexistent/elsewhere ] && ok "a link to somewhere else was moved, not followed" || bad "wrong link not backed up"
[ "$(readlink "$HOME/.zshenv")" = "$DATA/current/dotfiles/zshenv" ] && ok ".zshenv now links to the release" || bad ".zshenv not relinked"
setup --non-interactive --no-remote; check_exit 0 $?
is "$(find "$HOME" -maxdepth 1 -name '.zshenv.backup-*' | wc -l | tr -d ' ')" 1 "second run: no new backup"

# ------------------------------------------------------------------ (11) brains in a terminal
banner "(11) brains offered one by one in a terminal"
if script -q /dev/null true > /dev/null 2>&1 < /dev/null || script -qec true /dev/null > /dev/null 2>&1 < /dev/null; then
  fresh tty
  mkdir -p "$HOME/a1" "$HOME/a2" "$HOME/a3"
  for d in a1 a2 a3; do echo "# $d" > "$HOME/$d/CLAUDE.md"; done
  IN="$WORK/tty-in"
  printf '\ny\nn\ny\n' > "$IN" # confirm the name, add a1, skip a2, add a3
  if script -q /dev/null true > /dev/null 2>&1 < /dev/null; then
    { cat "$IN"; sleep 20; } | script -q /dev/null "$DATA/bin/claude-computer" setup --no-remote --no-dotfiles > "$WORK/out" 2> "$WORK/err" &
  else
    { cat "$IN"; sleep 20; } | script -qec "$DATA/bin/claude-computer setup --no-remote --no-dotfiles" /dev/null > "$WORK/out" 2> "$WORK/err" &
  fi
  SPID=$!
  # setup's last step before doctor is the commit of brains.toml; wait for it (or for script to end)
  for _ in $(seq 1 120); do
    case "$(git -C "$CC_HOME" log --format=%s 2> /dev/null)" in *"setup: brains.toml"*) break ;; esac
    kill -0 "$SPID" 2> /dev/null || break
    sleep 0.5
  done
  sleep 1
  kill "$SPID" 2> /dev/null; wait "$SPID" 2> /dev/null
  grep -q 'path = "~/a1"' "$CC_HOME/brains.toml" && grep -q 'path = "~/a3"' "$CC_HOME/brains.toml" && ok "a1 and a3 added" || bad "chosen brains not added: $(tail -n 5 "$CC_HOME/brains.toml" | tr '\n' '|')"
  grep -q 'a2' "$CC_HOME/brains.toml" && bad "a2 was added although declined" || ok "a2 declined, not added"
  git -C "$CC_HOME" log --format=%s > "$WORK/log11"; grep -q "setup: brains.toml" "$WORK/log11" && ok "brains.toml committed" || bad "brains.toml not committed: $(tr "\n" "|" < "$WORK/log11")"
else
  ok "no script(1) here: terminal case skipped"
fi

# ------------------------------------------------------------------ (12) the product not installed
banner "(12) the product is not installed"
fresh noinstall
export CC_DATA="$WORK/not-installed"
run "$PROD/bin/claude-computer" setup --non-interactive --no-remote --json; check_exit 0 $?
is "$(step instance)" "done" "the instance is made"
is "$(step dotfiles)" needs\ you "dotfiles need the installed release"
is "$(step settings)" needs\ you "settings need it too"
is "$(step plugin)" needs\ you "so does the plugin"
jq -e '.needs_you | map(select(test("claude-computer install"))) | length >= 1' "$WORK/out" > /dev/null && ok "needs_you: claude-computer install" || bad "no install item"
[ ! -e "$HOME/.zshrc" ] && ok "no dotfile linked into a checkout" || bad "linked into a checkout"
export CC_DATA="$DATA"

# ------------------------------------------------------------------ usage
banner "(13) usage and --help"
fresh usage
setup --repo nonsense; check_exit 2 $?
setup --repo a/b --no-remote; check_exit 2 $?
setup --host "bad name"; check_exit 2 $?
setup --bogus; check_exit 2 $?
run "$DATA/bin/claude-computer" --help; check_exit 0 $?
says "claude-computer setup"
says "--non-interactive"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
