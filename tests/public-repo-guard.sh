#!/usr/bin/env bash
# tests/public-repo-guard.sh — cc_refuse_public_repo (lib/common.sh) and cc.refuse_public_repo (lib/cc.py),
# on a stand-in `gh`. Offline: no GitHub, no network.
#
# Usage: ./tests/public-repo-guard.sh
#
# Cases, each in bash and in Python: (1) a PUBLIC origin is refused, exit 1, naming the repo · (2) PRIVATE and
# INTERNAL pass · (3) gh failing (offline, signed out) is exit 75, try later · (4) gh missing is exit 3 · (5)
# no origin, a local-path origin and a non-GitHub host pass without asking gh · (6) ssh, scp-style and https
# origins all ask gh about owner/repo, without .git · (7) CC_ALLOW_PUBLIC_REPO=1 lets a PUBLIC origin
# through without asking gh · (8) one lookup per origin per run · (9) EX_TEMPFAIL is 75 in both libraries
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile.
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
command -v python3 >/dev/null || { echo "python3 is required" >&2; exit 1; }

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-public-repo-guard.XXXXXX")" && pwd -P)"
. tests/home.sh
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset CC_ALLOW_PUBLIC_REPO

PASS=0
FAIL=0
ok() { printf '    ok   %s\n' "$1"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$1" >&2; FAIL=$((FAIL + 1)); }

# The stand-in gh: answers `gh repo view <slug> --json visibility --jq .visibility` from GH_STUB_MODE
# (public | private | internal | offline) and logs the slug it was asked about.
STUB="$WORK/stub"
mkdir -p "$STUB"
cat >"$STUB/gh" <<'EOF'
#!/usr/bin/env bash
[ "$1 $2" = "repo view" ] || exit 2
printf '%s\n' "$3" >>"$GH_LOG"
case "${GH_STUB_MODE:-offline}" in
  public) echo PUBLIC ;;
  private) echo PRIVATE ;;
  internal) echo INTERNAL ;;
  *) echo "error connecting to api.github.com" >&2; exit 1 ;;
esac
EOF
chmod +x "$STUB/gh"

# A PATH with the tools the library needs and no gh, for the "gh missing" case.
NOGH="$WORK/nogh"
mkdir -p "$NOGH"
for t in git awk sed perl dirname basename uname env bash cut tr cat grep head python3 timeout gtimeout; do
  p="$(command -v "$t" 2>/dev/null || true)"
  [ -n "$p" ] && [ -x "$p" ] && ln -sf "$p" "$NOGH/$t"
done

GH_LOG="$WORK/gh.log"
export GH_LOG

# A repo whose origin is $1 (none when empty), in $WORK/<name>.
repo() {
  local d="$WORK/$1"
  git init -q "$d"
  [ -z "${2:-}" ] || git -C "$d" remote add origin "$2"
  printf '%s' "$d"
}

# run_sh <mode> <dir> [<dir>…] → rc, out, and the slugs asked about in $GH_LOG
run_sh() {
  local mode="$1"; shift
  : >"$GH_LOG"
  out="$(GH_STUB_MODE="$mode" PATH="$STUB:$PATH" bash -c '
    . "$1/lib/common.sh"; shift
    for d in "$@"; do cc_refuse_public_repo "$d"; done' _ "$ROOT" "$@" 2>&1)"
  rc=$?
}
run_py() {
  local mode="$1"; shift
  : >"$GH_LOG"
  out="$(GH_STUB_MODE="$mode" PATH="$STUB:$PATH" python3 -c '
import sys
sys.path.insert(0, sys.argv[1] + "/lib")
import cc
try:
    for d in sys.argv[2:]:
        cc.refuse_public_repo(d)
except cc.CCError as e:
    print(e)
    sys.exit(e.code)
' "$ROOT" "$@" 2>&1)"
  rc=$?
}
asked() { wc -l <"$GH_LOG" | tr -d ' '; }
expect() { if [ "$rc" -eq "$1" ]; then ok "$2 (exit $1)"; else bad "$2: want exit $1, got $rc: $out"; fi; }
mentions() { case "$out" in *"$1"*) ok "message says: $1" ;; *) bad "no '$1' in: $out" ;; esac; }

PUB="$(repo pub 'git@github.com:example-owner/example-repo.git')"
HTTPS="$(repo https 'https://github.com/example-owner/example-repo')"
NONE="$(repo none)"
LOCAL="$(repo local "$WORK/some/bare.git")"
OTHER="$(repo other 'git@gitlab.example.com:example-owner/example-repo.git')"
URLSSH="$(repo urlssh 'ssh://git@github.com/example-owner/example-repo.git')"

for lang in sh py; do
  printf '\n%s\n' "$([ "$lang" = sh ] && echo 'lib/common.sh: cc_refuse_public_repo' || echo 'lib/cc.py: refuse_public_repo')"
  run() { "run_$lang" "$@"; }

  run public "$PUB"
  expect 1 "PUBLIC origin is refused"
  mentions "example-owner/example-repo"
  mentions "PUBLIC"
  mentions "CC_ALLOW_PUBLIC_REPO=1"

  run private "$PUB"; expect 0 "PRIVATE origin passes"
  run internal "$PUB"; expect 0 "INTERNAL origin passes"

  run offline "$PUB"
  expect 75 "gh failing is try later"
  mentions "Try again later"

  if [ "$lang" = sh ]; then
    out="$(GH_STUB_MODE=public PATH="$NOGH" bash -c '. "$1/lib/common.sh"; cc_refuse_public_repo "$2"' _ "$ROOT" "$PUB" 2>&1)"; rc=$?
  else
    out="$(PATH="$NOGH" python3 -c '
import sys
sys.path.insert(0, sys.argv[1] + "/lib")
import cc
try:
    cc.refuse_public_repo(sys.argv[2])
except cc.CCError as e:
    print(e)
    sys.exit(e.code)
' "$ROOT" "$PUB" 2>&1)"; rc=$?
  fi
  expect 3 "gh missing is a missing dependency"

  run public "$NONE";  expect 0 "no origin passes"
  if [ "$(asked)" = 0 ]; then ok "no origin: gh not asked"; else bad "no origin: gh was asked"; fi
  run public "$LOCAL"; expect 0 "a local-path origin passes"
  run public "$OTHER"; expect 0 "a non-GitHub host passes"
  if [ "$(asked)" = 0 ]; then ok "local and non-GitHub: gh not asked"; else bad "local or non-GitHub: gh was asked"; fi
  run public "$WORK/not-a-repo"; expect 0 "a folder that is not a repo passes"

  run private "$PUB" "$HTTPS" "$URLSSH"
  expect 0 "scp-style, https and ssh:// origins"
  if [ "$(sort -u "$GH_LOG" | tr '\n' ' ')" = "example-owner/example-repo " ]; then ok "each asks gh about owner/repo, no .git"; else bad "gh was asked: $(tr '\n' ' ' <"$GH_LOG")"; fi

  run public "$PUB" "$PUB"
  expect 1 "a PUBLIC origin is refused on the first call"
  if [ "$(asked)" = 1 ]; then ok "refused at once: one lookup"; else bad "lookups: $(asked)"; fi
  run private "$PUB" "$HTTPS" "$URLSSH" "$PUB"
  if [ "$(asked)" = 1 ]; then ok "one lookup per origin per run (4 calls, 1 lookup)"; else bad "lookups for 4 calls: $(asked)"; fi

  GH_STUB_MODE=public CC_ALLOW_PUBLIC_REPO=1 run public "$PUB"
  expect 0 "CC_ALLOW_PUBLIC_REPO=1 lets a PUBLIC origin through"
  if [ "$(asked)" = 0 ]; then ok "override: gh not asked"; else bad "override: gh was asked"; fi
done

printf '\nthe exit code\n'
sh_code="$(bash -c '. "$1/lib/common.sh"; echo "$EX_TEMPFAIL"' _ "$ROOT")"
py_code="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1] + "/lib"); import cc; print(cc.EX_TEMPFAIL)' "$ROOT")"
if [ "$sh_code" = 75 ] && [ "$py_code" = 75 ]; then ok "EX_TEMPFAIL is 75 in both libraries"; else bad "EX_TEMPFAIL: sh=$sh_code py=$py_code"; fi

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
