#!/usr/bin/env bash
# SessionStart hook (matcher: compact): after a long conversation is summarised, print this brain's
# state so the fresh context keeps it: the Resume line, the questions still waiting on you and `## Now`
# from TASKS.md. Stdout becomes session context, so it is capped at 60 lines and 4,000 bytes.
# Never fails the session. No TASKS.md in the brain: it prints nothing.
exec 2> /dev/null
command -v jq > /dev/null || exit 0

cwd="$(jq -r '.cwd // empty' 2> /dev/null)"
[ -d "$cwd" ] || cwd="$PWD"
brain="$(git -C "$cwd" rev-parse --show-toplevel 2> /dev/null)" || brain="$cwd"
tasks="$brain/TASKS.md"
[ -f "$tasks" ] || exit 0

# ## Now, without the heading; long lines cut; runs of blank lines squeezed.
now="$(awk '/^## /{ f = ($0 ~ /^## [Nn]ow[[:space:]]*$/); next } f' "$tasks" | cut -c1-300 | cat -s)"
resume="$(printf '%s\n' "$now" | grep -m1 -iE '^- \[ \] \*\*resume here' | cut -c1-700)"
now="$(printf '%s\n' "$now" | grep -viE '^- \[ \] \*\*resume here' | sed -e '/./,$!d')"

# The open questions: `questions` is on the PATH, or in the product when CC_PRODUCT says where it is.
questions=""
q="$(command -v questions)" || { [ -n "${CC_PRODUCT:-}" ] && q="$CC_PRODUCT/bin/questions"; }
if [ -n "${q:-}" ] && [ -x "$q" ]; then
  questions="$(cd "$brain" && "$q" list . --json 2> /dev/null \
    | jq -r '.[]? | "- \(.id): \(.text | .[0:200])" + (if .default then " (proposed: \(.default | .[0:120]))" else "" end)' 2> /dev/null \
    | head -8)"
fi

{
  echo "Context was just compacted. State of this brain ($(basename "$brain")), from TASKS.md:"
  [ -n "$resume" ] && printf 'Resume here: %s\n' "$(printf '%s' "$resume" | sed -E 's/^- \[ \] \*\*[Rr]esume here:?\*\*:? *//')"
  [ -n "$questions" ] && printf 'Questions waiting on you:\n%s\n' "$questions"
  [ -n "$now" ] && printf '## Now\n%s\n' "$now"
} | head -n 60 | head -c 4000
exit 0
