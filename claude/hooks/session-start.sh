#!/usr/bin/env bash
# SessionStart hook: sync the instance, report the secrets state, refresh vault task copies.
# Stdout becomes session context, so keep it to a few lines. Never fail the session.
# The instance (your repo of machines, secrets, tasks) comes from the env; the product (bin/, lib/)
# from the env, else from where this hook ships.
CC_HOME="${CC_HOME:-$HOME/claude-computer}"
CC_PRODUCT="${CC_PRODUCT:-$(cd -P "$(dirname "$0")/../.." 2>/dev/null && pwd)}"
# timeout is GNU coreutils; fall back to gtimeout, or run unguarded.
to() { local s="$1"; shift; if command -v timeout >/dev/null; then timeout "$s" "$@"; elif command -v gtimeout >/dev/null; then gtimeout "$s" "$@"; else "$@"; fi; }
[ -d "$CC_HOME/.git" ] || { echo "claude-computer: no instance at $CC_HOME — run /setup"; exit 0; }

# Fetch, then rebase onto the upstream branch, rather than `git pull --rebase`: sessions that start
# together fetch at once, and two fetches can leave FETCH_HEAD naming the branch twice, which pull
# refuses ("Cannot rebase onto multiple branches"). A second fetch covers a lost ref-lock race, and
# with nothing new upstream there is no rebase at all, so parallel sessions don't trip over each other.
sync() {
  to 20 git -C "$CC_HOME" fetch -q || { sleep 1; to 20 git -C "$CC_HOME" fetch -q; } || return 1
  git -C "$CC_HOME" merge-base --is-ancestor '@{u}' HEAD || git -C "$CC_HOME" rebase --autostash -q '@{u}'
}
if out="$(sync 2>&1)"; then
  echo "claude-computer: pulled ($(git -C "$CC_HOME" log -1 --format='%h %s' | cut -c1-72))"
else
  echo "claude-computer: pull FAILED — working from local copy. Resolve before editing docs/. ${out:0:200}"
fi

# Names and key state only: `secrets status` never decrypts.
if [ -x "$CC_PRODUCT/bin/secrets" ]; then
  st="$("$CC_PRODUCT/bin/secrets" status 2>&1)"; rc=$?
  if [ "$rc" -eq 0 ]; then
    echo "secrets: ok — $(printf '%s\n' "$st" | sed -n 's/^store: *//p' | head -1)"
    printf '%s\n' "$st" | grep -q '^backup key: none' && echo "secrets: no paper backup key yet — the user runs \`secrets backup-key\` in a terminal"
  else
    printf '%s\n' "$st" | grep -E 'none|no —|NOT|should|not installed' | head -3 | sed 's/^/secrets: /'
    echo "secrets: wrappers that need keys will fail until this is fixed (a human runs the command shown)."
  fi
fi

if [ -d "$HOME/vault" ]; then
  # New MacParakeet transcripts first, so the task map below reflects anything already routed.
  [ -f "$HOME/Library/Application Support/MacParakeet/macparakeet.db" ] && to 30 "$CC_PRODUCT/bin/transcripts-sync" 2>&1 | head -1
  to 30 "$CC_PRODUCT/bin/tasks-sync" 2>&1 | head -1
fi

# Questions the owner ended since this brain's session last looked: one line, or nothing. Quiet when
# there are none, when this folder is not a registered brain, or when questions or uv is missing.
if [ -x "$CC_PRODUCT/bin/questions" ] && command -v uv >/dev/null; then
  to 20 "$CC_PRODUCT/bin/questions" inbox . --hook 2>/dev/null | head -1
fi

# This brain's docs as one reading page (docs-build --view), rebuilt in the background so it never delays the session.
if [ -x "$CC_PRODUCT/bin/docs-build" ] && command -v pandoc >/dev/null && command -v uv >/dev/null; then
  ( to 120 "$CC_PRODUCT/bin/docs-build" --view "$CC_HOME" --title claude-computer --exclude 'templates/**' \
      --exclude CODE_OF_CONDUCT.md --exclude CONTRIBUTING.md --exclude SECURITY.md > /dev/null 2>&1 & )
fi
exit 0
