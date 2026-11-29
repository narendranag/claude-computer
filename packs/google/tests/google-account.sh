#!/usr/bin/env bash
# packs/google/tests/google-account.sh — the second-account plumbing in packs/google/lib/google_auth.py, offline.
#
# Usage: ./packs/google/tests/google-account.sh
#
# Cases: (1) no account: google.token and SCOPES · (2) --account NAME: google.token_acct_NAME, the same
# SCOPES, plus that account's ACCOUNT_SCOPES and nobody else's · (3) a bad account name is a usage error
# · (4) credentials() reads and writes the account's own token, asks for the account's scopes, and makes
# Google ask which account to sign in as — all on fake Google libraries and a fake secrets store ·
# (5) gcal, gmail, gdrive and gtasks each take --account, document it and hand it to use_account()
#
# Exit codes: 0 every case passed · 1 a case failed
#
# bash 3.2: no arrays, no mapfile.
set -uo pipefail

cd -P "$(dirname "$0")/../../.." || exit 1
command -v python3 >/dev/null || { echo "python3 is required" >&2; exit 1; }

PASS=0
FAIL=0
ok() { printf '    ok   %s\n' "$1"; PASS=$((PASS + 1)); }
bad() { printf '    FAIL %s\n' "$1" >&2; FAIL=$((FAIL + 1)); }

printf '\npacks/google/lib/google_auth.py\n'
ERR="$(mktemp "${TMPDIR:-/tmp}/cc-google-account.XXXXXX")"
. tests/home.sh
trap 'rm -rf "$ERR" "$CC_HOME"' EXIT
out="$(python3 - <<'EOF' 2>"$ERR"
import sys
import types

sys.path.insert(0, "lib")
sys.path.insert(0, "packs/google/lib")
import cc
import google_auth as g

results = []


def check(name, cond):
    results.append(("ok" if cond else "FAIL") + "   " + name)


# (1) no account
check("no account: token field is token", g.token_field() == "token")
check("no account: scopes are SCOPES", g.scopes() == g.SCOPES)

# (2) a named account
g.use_account("work")
check("account work: token field is token_acct_work", g.token_field() == "token_acct_work")
check("account work: scopes are SCOPES while ACCOUNT_SCOPES is empty", g.scopes() == g.SCOPES)
g.ACCOUNT_SCOPES["work"] = ["extra-scope"]
check("account work: its ACCOUNT_SCOPES are added", g.scopes() == g.SCOPES + ["extra-scope"])
g.use_account("home")
check("account home: other accounts' ACCOUNT_SCOPES are not", g.scopes() == g.SCOPES)
g.use_account(None)
check("use_account(None) goes back to the default", g.token_field() == "token" and g.scopes() == g.SCOPES)
g.use_account("")
check("use_account('') goes back to the default", g.token_field() == "token")

# (3) bad names
for name in ("Work", "a b", "work-1", "../x", "a_b"):
    try:
        g.use_account(name)
        check(f"bad name {name!r} is refused", False)
    except cc.CCError as e:
        check(f"bad name {name!r} is refused", e.code == cc.EX_USAGE)
g.use_account(None)

# (4) credentials() on fakes
store = {"credentials": '{"installed": {}}'}
written = {}
cc.secret = lambda name, field: store[field] if field in store else (_ for _ in ()).throw(cc.CCError(cc.EX_CONFIG, "unset"))
cc.set_secret = lambda name, field, value: written.__setitem__(field, value)

flows = []


class FakeCreds:
    valid = True
    expired = False
    refresh_token = "r"

    def to_json(self):
        return '{"fake": true}'


class FakeFlow:
    def __init__(self, scopes):
        self.scopes = scopes

    @classmethod
    def from_client_config(cls, client, scopes):
        f = cls(scopes)
        flows.append(f)
        return f

    def run_local_server(self, **kw):
        self.kw = kw
        return FakeCreds()


class FakeCredentials:
    seen = []

    @classmethod
    def from_authorized_user_info(cls, info, scopes):
        cls.seen.append(scopes)
        return FakeCreds()


def module(name, **attrs):
    m = types.ModuleType(name)
    m.__dict__.update(attrs)
    sys.modules[name] = m


for pkg in ("google", "google.auth", "google.auth.transport", "google.oauth2", "google_auth_oauthlib"):
    module(pkg)
module("google.auth.transport.requests", Request=object)
module("google.oauth2.credentials", Credentials=FakeCredentials)
module("google_auth_oauthlib.flow", InstalledAppFlow=FakeFlow)

# default account, nothing stored: sign in, store as google.token, no account prompt
g.credentials()
check("default sign-in stores google.token", list(written) == ["token"])
check("default sign-in asks for SCOPES", flows[-1].scopes == g.SCOPES)
check("default sign-in does not force the account chooser", "prompt" not in flows[-1].kw)

# named account, nothing stored: its own field, its own scopes, the account chooser
written.clear()
g.ACCOUNT_SCOPES["work"] = ["extra-scope"]
g.use_account("work")
g.credentials()
check("account sign-in stores google.token_acct_work", list(written) == ["token_acct_work"])
check("account sign-in asks for SCOPES plus ACCOUNT_SCOPES", flows[-1].scopes == g.SCOPES + ["extra-scope"])
check("account sign-in makes Google ask which account", flows[-1].kw.get("prompt") == "select_account consent")

# a stored token is used only when it covers every scope the account needs
written.clear()
flows.clear()
store["token_acct_work"] = '{"scopes": %s}' % __import__("json").dumps(g.SCOPES)
g.credentials()
check("a token missing an ACCOUNT_SCOPES scope asks for consent again", len(flows) == 1)
flows.clear()
store["token_acct_work"] = '{"scopes": %s}' % __import__("json").dumps(g.SCOPES + ["extra-scope"])
FakeCredentials.seen.clear()
g.credentials()
check("a token that covers them is used without a sign-in", not flows and FakeCredentials.seen == [g.SCOPES + ["extra-scope"]])
g.use_account(None)
flows.clear()
store["token"] = '{"scopes": %s}' % __import__("json").dumps(g.SCOPES)
g.credentials()
check("the default token ignores the account's scopes", not flows)

print("\n".join(results))
EOF
)"
rc=$?
printf '%s\n' "$out" | while IFS= read -r line; do
  case "$line" in
    ok*) printf '    %s\n' "$line" ;;
    FAIL*) printf '    %s\n' "$line" >&2 ;;
    *) [ -n "$line" ] && printf '    FAIL %s\n' "$line" >&2 ;;
  esac
done
PASS=$((PASS + $(printf '%s\n' "$out" | grep -c '^ok')))
FAIL=$((FAIL + $(printf '%s\n' "$out" | grep -vc '^ok\|^$')))
[ "$rc" -eq 0 ] || { bad "the Python checks crashed (rc $rc): $(tail -5 "$ERR")"; }

printf '\nthe wrappers\n'
for w in gcal gmail gdrive gtasks; do
  if grep -q 'ap.add_argument("--account")' "packs/google/bin/$w"; then ok "$w takes --account"; else bad "$w has no --account"; fi
  if grep -q 'google_auth.use_account(a.account)' "packs/google/bin/$w"; then ok "$w hands it to use_account()"; else bad "$w never calls use_account()"; fi
  if grep -q -- "--account NAME  act as a second Google account" "packs/google/bin/$w"; then ok "$w documents --account"; else bad "$w does not document --account"; fi
done

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
