#!/usr/bin/env bash
# tests/paths.sh — the two roots: CC_PRODUCT (the release a tool runs from) and CC_HOME (your instance).
#
# Usage: ./tests/paths.sh
#
# Cases: CC_PRODUCT is found from the lib's own location, through a symlinked folder and a symlinked
# file, in bash and in Python · CC_PRODUCT can be overridden for development · CC_HOME defaults to
# ~/claude-computer and follows the env · the path helpers · CC_ROOT is gone from every script, test,
# hook and doc that is not a record of the past · no script in bin/ computes a root of its own.
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile.
# SC2015: `ok` and `bad` never fail, so A && ok || bad is if-then-else here.
# SC2016: the patterns are meant to reach grep unexpanded.
# shellcheck disable=SC2015,SC2016
set -uo pipefail

cd -P "$(dirname "$0")/.." || exit 1
REPO="$(pwd -P)"
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cc-paths-test.XXXXXX")" && pwd -P)"
. tests/home.sh
trap 'rm -rf "$WORK" "$CC_HOME"' EXIT

PASS=0
FAIL=0
ok()  { printf '    ok   %s\n' "$*"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$*" >&2; FAIL=$((FAIL + 1)); }
is()  { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3: want '$2', got '$1'"; fi; }
banner() { printf '\n%s\n' "== $1"; }

# sh_eval <lib dir> <expression> [VAR=value…]: the expression, after sourcing <lib dir>/common.sh in a clean shell.
sh_eval() {
  local lib="$1" expr="$2"; shift 2
  env -i PATH="$PATH" HOME="$WORK/home" "$@" bash -c '. "$1/common.sh"; eval "$2"' _ "$lib" "$expr"
}
# py_eval <lib dir> <expression> [VAR=value…]: the expression, after importing <lib dir>/cc.py.
py_eval() {
  local lib="$1" expr="$2"; shift 2
  env -i PATH="$PATH" HOME="$WORK/home" "$@" python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); import cc; print(eval(sys.argv[2]))' "$lib" "$expr"
}

banner "(1) CC_PRODUCT is where the lib is, links resolved"
mkdir -p "$WORK/home" "$WORK/links/real"
ln -s "$REPO/lib" "$WORK/links/lib-dir"                   # a symlinked folder
ln -s "$REPO/lib/common.sh" "$WORK/links/common.sh"       # a symlinked file
ln -s "$REPO/lib/cc.py" "$WORK/links/cc.py"
is "$(sh_eval "$REPO/lib" 'echo "$CC_PRODUCT"')" "$REPO" "bash, direct"
is "$(sh_eval "$WORK/links/lib-dir" 'echo "$CC_PRODUCT"')" "$REPO" "bash, through a symlinked lib dir"
is "$(sh_eval "$WORK/links" 'echo "$CC_PRODUCT"')" "$REPO" "bash, through a symlinked common.sh"
is "$(py_eval "$REPO/lib" 'cc.PRODUCT')" "$REPO" "python, direct"
is "$(py_eval "$WORK/links/lib-dir" 'cc.PRODUCT')" "$REPO" "python, through a symlinked lib dir"
is "$(py_eval "$WORK/links" 'cc.PRODUCT')" "$REPO" "python, through a symlinked cc.py"
# A relative link is followed from the link's own folder.
mkdir -p "$WORK/rel/a"
ln -s "../../links/common.sh" "$WORK/rel/a/common.sh"
is "$(sh_eval "$WORK/rel/a" 'echo "$CC_PRODUCT"')" "$REPO" "bash, through a relative link to a link"
# A script that sources the lib through a symlinked bin dir finds the same product.
ln -s "$REPO/bin" "$WORK/links/bin-dir"
out="$(env -i PATH="$PATH" HOME="$WORK/home" "$WORK/links/bin-dir/schedule" --help 2>&1 | head -1)"
case "$out" in *schedule*) ok "a bin script run through a symlinked bin dir starts" ;; *) bad "bin script through a symlinked bin dir: $out" ;; esac

banner "(2) CC_PRODUCT can be overridden, for development"
is "$(sh_eval "$REPO/lib" 'echo "$CC_PRODUCT"' CC_PRODUCT=/dev/shm/dev)" "/dev/shm/dev" "bash"
is "$(py_eval "$REPO/lib" 'cc.PRODUCT' CC_PRODUCT=/dev/shm/dev)" "/dev/shm/dev" "python"

banner "(3) CC_HOME: ~/claude-computer by default, the env otherwise"
is "$(sh_eval "$REPO/lib" 'echo "$CC_HOME"')" "$WORK/home/claude-computer" "bash default"
is "$(sh_eval "$REPO/lib" 'echo "$CC_HOME"' CC_HOME="$WORK/inst")" "$WORK/inst" "bash override"
is "$(py_eval "$REPO/lib" 'cc.HOME')" "$WORK/home/claude-computer" "python default"
is "$(py_eval "$REPO/lib" 'cc.HOME' CC_HOME="$WORK/inst")" "$WORK/inst" "python override"
is "$(sh_eval "$REPO/lib" 'echo "$CC_SECRETS_FILE"' CC_HOME="$WORK/inst")" "$WORK/inst/secrets/secrets.yaml" "the store is in the instance (bash)"
is "$(py_eval "$REPO/lib" 'cc.SECRETS_FILE' CC_HOME="$WORK/inst")" "$WORK/inst/secrets/secrets.yaml" "the store is in the instance (python)"

banner "(4) the helpers"
is "$(sh_eval "$REPO/lib" 'cc_product_path; cc_product_path templates/vault' CC_HOME="$WORK/inst")" "$REPO
$REPO/templates/vault" "cc_product_path"
is "$(sh_eval "$REPO/lib" 'cc_home_path; cc_home_path secrets/secrets.yaml' CC_HOME="$WORK/inst")" "$WORK/inst
$WORK/inst/secrets/secrets.yaml" "cc_home_path"
is "$(sh_eval "$REPO/lib" 'cc_machine_file alpha' CC_HOME="$WORK/inst")" "$WORK/inst/machines/alpha.md" "cc_machine_file <host>"
is "$(py_eval "$REPO/lib" 'cc.product_path("templates", "vault")')" "$REPO/templates/vault" "cc.product_path"
is "$(py_eval "$REPO/lib" 'cc.home_path("secrets", "secrets.yaml")' CC_HOME="$WORK/inst")" "$WORK/inst/secrets/secrets.yaml" "cc.home_path"
is "$(py_eval "$REPO/lib" 'cc.machine_file("alpha")' CC_HOME="$WORK/inst")" "$WORK/inst/machines/alpha.md" "cc.machine_file(host)"
mf="$(sh_eval "$REPO/lib" 'cc_machine_file' CC_HOME="$WORK/inst")"
case "$mf" in "$WORK/inst/machines/"*.md) ok "cc_machine_file with no host is this machine's" ;; *) bad "cc_machine_file: $mf" ;; esac

banner "(5) the skeleton an instance starts from"
for f in machines/_example.md secrets/README.md secrets/secrets.example.yaml settings.overlay.example.json \
  instance.toml packs.toml brains.toml README.md .gitignore .github/workflows/ci.yml; do
  [ -f "templates/instance/$f" ] && ok "templates/instance/$f" || bad "templates/instance/$f is missing"
done
for old in docs/machines secrets settings/overlay.example.json analytics.defaults.example.yaml; do
  [ -e "$old" ] && bad "$old is still in the product" || ok "no $old in the product"
done

banner "(6) CC_ROOT is gone"
# What may still say the word: this test and its helper, the changelog and the decision log (records
# of the past).
hits="$(grep -rIn 'CC_ROOT' . --exclude-dir=.git --exclude-dir=node_modules \
  --exclude=CHANGELOG.md --exclude=TEMPLATE-DECISIONS.md --exclude=paths.sh --exclude=home.sh || true)"
if [ -z "$hits" ]; then ok "no CC_ROOT"; else bad "CC_ROOT is still used:"; printf '%s\n' "$hits" | sed 's/^/         | /' >&2; fi

banner "(7) no script computes a root of its own"
# Allowed in bin/: the two bootstrap lines that load the lib. docs-build is the exception on purpose:
# it vendors itself into repos that have neither lib/ nor an instance; new-tool holds the text of the
# tools it writes, which locate the product themselves.
boot_sh='^[0-9]+:\. "\$\(dirname "\$0"\)/\.\./lib/common\.sh"$'
boot_py='^[0-9]+:sys\.path\.insert\(0, str\(Path\(__file__\)\.resolve\(\)\.parent\.parent / "lib"\)\)$'
bad_lines=""
for f in bin/*; do
  [ -f "$f" ] || continue
  [ "$f" = bin/docs-build ] && continue
  [ "$f" = bin/new-tool ] && continue # it writes tools that locate the product (its templates are text)
  hits="$(grep -nE 'dirname "\$0"|dirname \$0|BASH_SOURCE|__file__|\.\./\.\.' "$f" | grep -vE "$boot_sh" | grep -vE "$boot_py" || true)"
  [ -z "$hits" ] || bad_lines="$bad_lines
$f: $hits"
done
if [ -z "$bad_lines" ]; then ok "bin/ finds the lib with the one bootstrap line and nothing else"; else bad "a script in bin/ locates a root itself:$bad_lines"; fi
# A pack's tools sit two folders deeper (packs/<name>/bin), so their bootstrap line climbs three; a pack that
# has a lib/ of its own adds one line for the lib beside its bin/ (a Python tool the line the core uses, a bash
# tool a `. "$(dirname "$0")/../lib/<name>.sh"`).
pboot_sh='^[0-9]+:\. "\$\(dirname "\$0"\)/\.\./\.\./\.\./lib/common\.sh"$'
pown_sh='^[0-9]+:\. "\$\(dirname "\$0"\)/\.\./lib/[a-z0-9-]+\.sh"$'
pboot_py='^[0-9]+:sys\.path\.insert\(0, str\(Path\(__file__\)\.resolve\(\)\.parent\.parent\.parent\.parent / "lib"\)\)( +# .*)?$'
# ...and a pack's own lib/ (packs/<name>/lib) is the folder beside its bin/, the same line the core's tools use.
pown_py='^[0-9]+:sys\.path\.insert\(0, str\(Path\(__file__\)\.resolve\(\)\.parent\.parent / "lib"\)\)( +# .*)?$'
bad_lines=""
for f in packs/*/bin/*; do
  [ -f "$f" ] || continue
  hits="$(grep -nE 'dirname "\$0"|dirname \$0|BASH_SOURCE|__file__|\.\./\.\.' "$f" | grep -vE "$pboot_sh" | grep -vE "$pboot_py" | grep -vE "$pown_sh" | grep -vE "$pown_py" || true)"
  [ -z "$hits" ] || bad_lines="$bad_lines
$f: $hits"
done
if [ -z "$bad_lines" ]; then ok "a pack's bin/ finds the lib with its one bootstrap line and nothing else"; else bad "a pack's tool locates a root itself:$bad_lines"; fi
hits="$(grep -nE 'Path\(__file__\)|BASH_SOURCE' lib/*.py lib/*.sh | grep -vE 'lib/(cc\.py|common\.sh):' || true)"
if [ -z "$hits" ]; then ok "only the two libs look at their own location"; else bad "lib file locates a root: $hits"; fi
# The instance's default folder is written once, in the libs; security-check repeats it because it
# is piped to a box over SSH and sources nothing.
hits="$(grep -rInE '(\$HOME|~)/claude-computer' bin packs --exclude-dir=__pycache__ | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' | grep -vE '^bin/(security-check|schedule|docs-build):' || true)"
if [ -z "$hits" ]; then ok "no script in bin/ hard-codes the instance's folder"; else bad "hard-coded instance folder: $hits"; fi
hits="$(grep -rInE 'docs/machines' bin lib claude/hooks --exclude-dir=__pycache__ | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' || true)"
if [ -z "$hits" ]; then ok "nothing reads docs/machines"; else bad "docs/machines is still read: $hits"; fi

# Tests start from the resolved repo root: tools print resolved paths, and on macOS a checkout under
# /var (the pre-push gate makes one) is really /private/var.
hits="$(grep -nE '^cd "\$\(dirname "\$0"\)' tests/*.sh || true)"
if [ -z "$hits" ]; then ok "every test cds to the resolved root (cd -P)"; else bad "a test cds without -P: $hits"; fi

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
