"""Workspace choice in the google pack's analytics, against stand-in GTM service objects (no network).

Run by packs/google/tests/analytics.sh with the repo root as its one argument; exits 1 on the first failed check.
"""
import importlib.machinery
import importlib.util
import sys
from pathlib import Path

root = Path(sys.argv[1])
loader = importlib.machinery.SourceFileLoader("analytics", str(root / "packs" / "google" / "bin" / "analytics"))
spec = importlib.util.spec_from_loader("analytics", loader)
an = importlib.util.module_from_spec(spec)
loader.exec_module(an)

CONTAINER = "accounts/1/containers/2"


class Call:
    def __init__(self, value):
        self.value = value

    def execute(self):
        return self.value


class Workspaces:
    """What `accounts().containers().workspaces()` offers: list and create."""

    def __init__(self, items):
        self.items, self.created = items, []

    def list(self, parent):
        return Call({"workspace": self.items} if self.items else {})

    def create(self, parent, body):
        self.created.append(body)
        return Call({"path": f"{CONTAINER}/workspaces/9", **body})


def check(name, cond):
    print(("    ok   " if cond else "    FAIL ") + name)
    if not cond:
        sys.exit(1)


ws = Workspaces([{"path": f"{CONTAINER}/workspaces/5"}, {"path": f"{CONTAINER}/workspaces/6"}])
check("the stored workspace is kept while the container lists it",
      an.usable_workspace(ws, CONTAINER, f"{CONTAINER}/workspaces/6")["path"].endswith("/6"))
check("a stale stored path falls back to the first listed workspace",
      an.usable_workspace(ws, CONTAINER, f"{CONTAINER}/workspaces/1")["path"].endswith("/5"))
check("nothing is created while one is usable", not ws.created)

ws = Workspaces([])
made = an.usable_workspace(ws, CONTAINER, f"{CONTAINER}/workspaces/1")
check("none listed: a fresh workspace is created", made["path"].endswith("/9") and len(ws.created) == 1)
check("the new workspace is named analytics <date>", ws.created[0]["name"].startswith("analytics 20"))

ws = Workspaces([])
plan = an.Plan(True)
check("a dry run announces the create and makes none",
      an.usable_workspace(ws, CONTAINER, "", plan) is None and not ws.created and len(plan.lines) == 1)
