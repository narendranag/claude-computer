# shellcheck shell=bash
# Source at the top of every test, so none reads or writes a real instance (~/claude-computer):
# CC_HOME is a fresh temp dir, removed on exit. CC_ROOT is gone; CC_PRODUCT is whatever the libs
# compute from the tree under test (this checkout, or a copy a test makes), never an inherited value.
unset CC_ROOT CC_PRODUCT
CC_HOME="$(mktemp -d "${TMPDIR:-/tmp}/cc-test-home.XXXXXX")" || exit 1
export CC_HOME
trap 'rm -rf "$CC_HOME"' EXIT
