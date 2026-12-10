#!/usr/bin/env bash
# tests/pre-push.sh — drive .githooks/pre-push the way git does (ref lines on stdin) against a
# throwaway repo with a bare remote, and check what it runs and when it refuses a push.
#
# Usage: ./tests/pre-push.sh
#
# The shellcheck and uvx commands are stubs that log their arguments, so nothing reaches the network; the
# tests the hook runs are one-line scripts that log too. git, bash -n and jq are real.
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile.
# shellcheck disable=SC2016 # the stubs and tests are written out with $STUB_LOG unexpanded
set -uo pipefail

HOOK="$(cd "$(dirname "$0")/.." && pwd)/.githooks/pre-push"
[ -x "$HOOK" ] || { echo "pre-push is not executable" >&2; exit 1; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/cc-pre-push-test.XXXXXX")"
. "$(dirname "$0")/home.sh"
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT
STUBS="$WORK/stubs"
mkdir -p "$STUBS"
export STUB_LOG="$WORK/log"
for tool in shellcheck uvx; do
  printf '#!/bin/sh\necho "%s $*" >> "$STUB_LOG"\n' "$tool" > "$STUBS/$tool"
  chmod +x "$STUBS/$tool"
done

# A hermetic git: no user config, no inherited repo from the hook that may be running us.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com

PASS=0
FAIL=0
ok() { printf '    ok   %s\n' "$1"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$1" >&2; FAIL=$((FAIL + 1)); }

REPO="$WORK/repo"
git init -q --bare -b main "$WORK/remote.git"
git init -q -b main "$REPO"
git -C "$REPO" remote add origin "$WORK/remote.git"
mkdir -p "$REPO/bin" "$REPO/lib" "$REPO/tests" "$REPO/docs" "$REPO/settings"
mkdir -p "$REPO/packs/alpha/bin" "$REPO/packs/alpha/tests" "$REPO/packs/beta/tests"
printf '#!/usr/bin/env bash\necho a\n' > "$REPO/bin/a"
printf '#!/usr/bin/env bash\necho c\n' > "$REPO/bin/c"
printf '#!/usr/bin/env -S uv run --script\nprint(1)\n' > "$REPO/bin/p"
printf 'cc_x() { :; }\n' > "$REPO/lib/common.sh"
printf '#!/usr/bin/env bash\necho "ran a" >> "$STUB_LOG"\n' > "$REPO/tests/a.sh"
printf '#!/usr/bin/env bash\necho "ran b" >> "$STUB_LOG"\n' > "$REPO/tests/b.sh"
printf '#!/usr/bin/env bash\necho "ran c-dry-run" >> "$STUB_LOG"\n' > "$REPO/tests/c-dry-run.sh"
printf '#!/usr/bin/env bash\necho "ran packs" >> "$STUB_LOG"\n' > "$REPO/tests/packs.sh"
printf '#!/usr/bin/env bash\necho "ran plugin-layout" >> "$STUB_LOG"\n' > "$REPO/tests/plugin-layout.sh"
printf '#!/usr/bin/env bash\necho t\n' > "$REPO/packs/alpha/bin/tool"
printf '#!/usr/bin/env bash\necho "ran alpha-one" >> "$STUB_LOG"\n' > "$REPO/packs/alpha/tests/one.sh"
printf '#!/usr/bin/env bash\necho "ran alpha-two" >> "$STUB_LOG"\n' > "$REPO/packs/alpha/tests/two.sh"
printf '#!/usr/bin/env bash\necho "ran beta-one" >> "$STUB_LOG"\n' > "$REPO/packs/beta/tests/one.sh"
printf '# docs\n' > "$REPO/docs/x.md"
printf '{}\n' > "$REPO/settings/base.json"
chmod +x "$REPO"/bin/* "$REPO"/tests/*.sh "$REPO"/packs/*/bin/* "$REPO"/packs/*/tests/*.sh
git -C "$REPO" add -A
git -C "$REPO" commit -q -m base
git -C "$REPO" push -q origin main
BASE="$(git -C "$REPO" rev-parse main)"
ZERO=0000000000000000000000000000000000000000

# A branch from main with one change: prepare "$1" (a shell snippet run in the repo), commit it.
change() {
  git -C "$REPO" checkout -q -B t main
  (cd "$REPO" && eval "$1")
  git -C "$REPO" add -A
  git -C "$REPO" commit -q -m change
}
# Run the hook as git would: "<local ref> <local sha> <remote ref> <remote sha>" on stdin.
# Sets rc and out; the stub log is what the hook ran.
push() {
  : > "$STUB_LOG"
  out="$(printf '%s\n' "$1" | (cd "$REPO" && PATH="$STUBS:$PATH" "$HOOK" origin) 2>&1)"
  rc=$?
}
head_sha() { git -C "$REPO" rev-parse HEAD; }
logged() { grep -qF -- "$1" "$STUB_LOG"; }
expect_rc() { if [ "$rc" -eq "$1" ]; then ok "$2"; else bad "$2 (rc $rc, want $1): $out"; fi; }
expect_log() { if logged "$1"; then ok "ran: $1"; else bad "did not run: $1 (log: $(tr '\n' '|' < "$STUB_LOG"))"; fi; }
expect_no_log() { if logged "$1"; then bad "ran, should not have: $1"; else ok "did not run: $1"; fi; }

printf '\ndocs only\n'
change 'echo more >> docs/x.md'
push "refs/heads/main $(head_sha) refs/heads/main $BASE"
expect_rc 0 "a Markdown-only push passes"
expect_no_log "shellcheck"
expect_no_log "ran "

printf '\na changed script\n'
change 'echo "# touched" >> bin/a'
push "refs/heads/main $(head_sha) refs/heads/main $BASE"
expect_rc 0 "a clean bin/a passes"
expect_log "shellcheck --exclude=SC1091 -- bin/a"
expect_log "uvx --quiet --from shellcheck-py>=0.11,<0.12 shellcheck"
pin="$(sed -n "s/.*--from '\\(shellcheck-py[^']*\\)'.*/\\1/p" "$HOOK")"
if [ -n "$pin" ] && grep -qF "pipx install '$pin'" "$(dirname "$HOOK")/../.github/workflows/ci.yml"; then
  ok "the hook's shellcheck pin ($pin) is CI's"
else bad "the hook's shellcheck pin ('$pin') is not the one CI installs"; fi
expect_log "ran a"
expect_no_log "ran b"

printf '\na syntax error\n'
change 'echo "if then" >> bin/a'
push "refs/heads/main $(head_sha) refs/heads/main $BASE"
expect_rc 1 "bash -n refuses the push"
case "$out" in *"bash -n failed: bin/a"*) ok "the message names the file" ;; *) bad "no 'bash -n failed: bin/a' in: $out" ;; esac

printf '\na failing test\n'
change 'printf "#!/usr/bin/env bash\necho \"FAIL a\"\nexit 1\n" > tests/a.sh'
push "refs/heads/main $(head_sha) refs/heads/main $BASE"
expect_rc 1 "a failing tests/a.sh refuses the push"
case "$out" in *"FAIL a"*"push refused"*) ok "the failure is shown, then the refusal" ;; *) bad "output was: $out" ;; esac

printf '\na dry-run test follows its script\n'
change 'echo "# touched" >> bin/c'
push "refs/heads/main $(head_sha) refs/heads/main $BASE"
expect_rc 0 "bin/c passes"
expect_log "ran c-dry-run"

printf '\nPython goes to ruff\n'
change 'echo "print(2)" >> bin/p'
push "refs/heads/main $(head_sha) refs/heads/main $BASE"
expect_rc 0 "bin/p passes"
expect_log "uvx --quiet ruff@0.14.0 check bin/p"
expect_no_log "shellcheck"

printf '\nlib/ runs every test\n'
change 'echo "# touched" >> lib/common.sh'
push "refs/heads/main $(head_sha) refs/heads/main $BASE"
expect_rc 0 "a lib/ change passes"
expect_log "ran a"
expect_log "ran b"
expect_log "ran c-dry-run"
expect_log "lib/common.sh"

printf '\na pack: its own tests, the pack and plugin-layout tests, its bin/ linted\n'
change 'echo "# touched" >> packs/alpha/bin/tool'
push "refs/heads/main $(head_sha) refs/heads/main $BASE"
expect_rc 0 "a changed pack tool passes"
expect_log "shellcheck --exclude=SC1091 -- packs/alpha/bin/tool"
expect_log "ran alpha-one"
expect_log "ran alpha-two"
expect_log "ran packs"
expect_log "ran plugin-layout"
expect_no_log "ran beta-one"
expect_no_log "ran c-dry-run"

printf '\na pack file that is not code still runs the pack tests\n'
change 'echo more > packs/beta/README.md'
push "refs/heads/main $(head_sha) refs/heads/main $BASE"
expect_rc 0 "a pack's Markdown passes"
expect_log "ran beta-one"
expect_log "ran packs"
expect_no_log "ran alpha-one"

printf '\na failing pack test refuses the push\n'
change 'printf "#!/usr/bin/env bash\necho \"FAIL beta\"\nexit 1\n" > packs/beta/tests/one.sh'
push "refs/heads/main $(head_sha) refs/heads/main $BASE"
expect_rc 1 "a failing packs/beta/tests/one.sh refuses the push"
case "$out" in *"FAIL beta"*"push refused"*) ok "the failure is shown, then the refusal" ;; *) bad "output was: $out" ;; esac

printf '\nsettings/base.json\n'
change 'echo "{" > settings/base.json'
push "refs/heads/main $(head_sha) refs/heads/main $BASE"
expect_rc 1 "invalid settings/base.json refuses the push"

printf '\na new branch compares against origin/main\n'
change 'echo "# touched" >> tests/b.sh'
push "refs/heads/feat $(head_sha) refs/heads/feat $ZERO"
expect_rc 0 "a new branch passes"
expect_log "ran b"
expect_no_log "ran a"

printf '\nwhat is pushed, not the working tree\n'
change 'echo "# touched" >> bin/a'
echo "if then" >> "$REPO/bin/a"
push "refs/heads/main $(head_sha) refs/heads/main $BASE"
expect_rc 0 "an uncommitted break in the working tree is not checked"
git -C "$REPO" checkout -q -- bin/a

printf '\ndeleting a remote branch\n'
push "(delete) $ZERO refs/heads/old $BASE"
expect_rc 0 "a deletion passes"
expect_no_log "ran "

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
