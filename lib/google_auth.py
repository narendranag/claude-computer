"""OAuth for the gcal / gmail / gdrive / gtasks wrappers (and analytics).

One OAuth client (Desktop app) and one token shared by every Google wrapper, both in the
secrets store (docs/SECRETS.md):
  google.credentials   the downloaded credentials.json
  google.token         the authorised token (written by the first run)
  google.token_acct_<account>
                       a second Google account (`--account <account>` on gcal/gmail/gdrive/gtasks, through
                       use_account()): the same client and SCOPES, its own sign-in. No account: google.token

Nothing is written to disk. First run opens a browser for consent (the human does this).

The access token lasts an hour, so it is refreshed in memory on each run and never stored:
writing it back would commit the store once an hour on every machine, and every machine's
commit would conflict with the others'. The token is written back (through `secrets set`,
which commits) only when Google issues a new refresh token, and after the first consent.
"""

from __future__ import annotations

import json
import re
import socket
import sys

import cc

# IPv4 first. httplib2 connects to the first address it is given and gives up on a timeout, so
# on a network where IPv6 resolves but has no route, every call hung. IPv6 is still tried,
# after IPv4. Patched here because every wrapper that talks to Google imports this module.
_getaddrinfo = socket.getaddrinfo


def _ipv4_first(*args, **kwargs):
    return sorted(_getaddrinfo(*args, **kwargs), key=lambda a: a[0] != socket.AF_INET)


socket.getaddrinfo = _ipv4_first

# What one sign-in grants. Changing this list makes the next run ask for consent again
# (credentials() notices the stored token lacks a scope). each scope is annotated with what needs it.
_G = "https://www.googleapis.com/auth/"
SCOPES = [
    _G + "gmail.modify",            # read, send, draft, label, archive; not permanent delete
    _G + "calendar.events",
    _G + "calendar.calendarlist.readonly",  # gcal calendars / list across all of them
    _G + "drive",
    _G + "documents",
    _G + "spreadsheets",
    _G + "presentations",
    _G + "contacts",                # People API
    _G + "tasks",                   # gtasks: read lists, note hand-offs, mark tasks done
    _G + "chat.messages",           # Google Chat (Workspace accounts only, Google says)
    _G + "chat.spaces.readonly",
    _G + "meetings.space.created",  # Meet: create spaces, read their conferences
    _G + "meetings.space.readonly",
    _G + "analytics.readonly",      # Analytics Data API (reports)
    _G + "analytics.edit",          # Analytics Admin: create properties and data streams
    _G + "tagmanager.readonly",
    _G + "tagmanager.edit.containers",         # containers, workspaces, tags, triggers
    _G + "tagmanager.edit.containerversions",  # create versions
    _G + "tagmanager.publish",                 # make a version live (always asked about first)
]

# Scopes a named account gets on top of SCOPES, so adding one asks only that account to sign in
# again, not the default one. Empty here; an instance fills it in, e.g. a Workspace account that
# needs the directory: {"work": [_G + "directory.readonly"]}
ACCOUNT_SCOPES: dict[str, list[str]] = {}

# The account the wrappers act as; "" is the default account, on google.token. Set by use_account().
_account = ""


def use_account(name: str | None) -> None:
    """Act as a named account (`--account NAME`): its token is google.token_acct_NAME."""
    global _account
    if name and not re.fullmatch(r"[a-z0-9]+", name):
        raise cc.CCError(cc.EX_USAGE, f"not an account name (lower-case letters and digits): {name}")
    _account = name or ""


def token_field() -> str:
    """The secret field holding the current account's token."""
    return f"token_acct_{_account}" if _account else "token"


def scopes() -> list[str]:
    """What the current account is asked for: SCOPES plus its own ACCOUNT_SCOPES."""
    return SCOPES + ACCOUNT_SCOPES.get(_account, [])


def credentials():
    from google.auth.transport.requests import Request
    from google.oauth2.credentials import Credentials
    from google_auth_oauthlib.flow import InstalledAppFlow

    field, wanted = token_field(), scopes()
    creds = None
    try:
        info = json.loads(cc.secret("google", field))
        # A token granted before the scopes grew would refresh fine and then fail with 403s: ask again.
        if set(wanted) <= set(info.get("scopes") or []):
            creds = Credentials.from_authorized_user_info(info, wanted)
    except cc.CCError as e:
        if e.code != cc.EX_CONFIG:
            raise

    if creds and creds.valid:
        return creds
    if creds and creds.expired and creds.refresh_token:
        before = creds.refresh_token
        creds.refresh(Request())
        if creds.refresh_token and creds.refresh_token != before:
            cc.set_secret("google", field, creds.to_json())
        return creds
    client = json.loads(cc.secret("google", "credentials"))
    flow = InstalledAppFlow.from_client_config(client, wanted)
    extra = {}
    if _account:
        # The browser is usually signed in to the default account already: make Google ask which one.
        print(f"google: sign in as the {_account!r} account, not the default one", file=sys.stderr)
        extra = {"prompt": "select_account consent"}
    creds = flow.run_local_server(port=0, open_browser=True, **extra)
    cc.set_secret("google", field, creds.to_json())
    return creds


def service(name: str, version: str):
    from googleapiclient.discovery import build

    return build(name, version, credentials=credentials(), cache_discovery=False)
