"""Time budgets for the tests, read from pytest's junit report.

    uv run pytest -o junit_family=xunit1 --junitxml=junit.xml
    python3 scripts/test_budget.py junit.xml [--print-only]

A test file's time is the sum of its testcases' times, and pytest counts a testcase's fixture setup and teardown
in its time, so a slow fixture shows up here (`--durations` misses teardown). Each file is held to a budget, and
the whole run to one:

    TEST_BUDGET_UNIT_S          seconds per unit file (default 1)
    TEST_BUDGET_INTEGRATION_S   seconds per integration file (default 10)
    TEST_BUDGET_RUN_S           seconds for the whole run (default 60)
    CI_INTEGRATION_GLOB         which files are integration tests: space separated globs, `*` crosses `/`
                                (default tests/integration/*)

They come from the environment, which `just test` fills from .github/ci/config. An unset or empty one is the
default. A file that is slow on purpose says so in its first 10 lines, `# budget: breadth - <why>`, and is
listed but not held to its file budget (the run budget still counts it).

`just test` fails when something is over. CI passes --print-only: a runner is slower than your machine, so there
the numbers are printed and never fail the run.

Exit codes: 0 within budget (or --print-only) · 1 over budget · 2 usage, or a junit file that cannot be read.
"""

import argparse
import fnmatch
import os
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import NoReturn

DEFAULTS = {
    "TEST_BUDGET_UNIT_S": 1.0,
    "TEST_BUDGET_INTEGRATION_S": 10.0,
    "TEST_BUDGET_RUN_S": 60.0,
}
DEFAULT_INTEGRATION_GLOB = "tests/integration/*"
SHOWN = 10


def die(message: str) -> NoReturn:
    print(f"test_budget: {message}", file=sys.stderr)
    sys.exit(2)


def budget(name: str) -> float:
    raw = os.environ.get(name, "").strip()
    if not raw:
        return DEFAULTS[name]
    try:
        return float(raw)
    except ValueError:
        die(f"{name} is {raw!r}, not a number of seconds")


def source_file(classname: str) -> str:
    """The test file for a junit classname (tests.unit.test_cli.TestX -> tests/unit/test_cli.py)."""
    parts = classname.split(".")
    for n in range(len(parts), 0, -1):
        candidate = "/".join(parts[:n]) + ".py"
        if Path(candidate).is_file():
            return candidate
    return "/".join(parts) + ".py"


def file_times(junit: str) -> dict[str, float]:
    try:
        root = ET.parse(junit).getroot()
    except (OSError, ET.ParseError) as e:
        die(f"cannot read {junit}: {e}")
    times: dict[str, float] = {}
    for case in root.iter("testcase"):
        path = case.get("file") or source_file(case.get("classname", "unknown"))
        times[path] = times.get(path, 0.0) + float(case.get("time", "0"))
    return {path: round(t, 3) for path, t in times.items()}


def is_breadth(path: str) -> bool:
    """True when the file's first 10 lines have a `# budget: breadth` comment."""
    try:
        with open(path, encoding="utf-8") as f:
            head = [next(f, "") for _ in range(10)]
    except OSError:
        return False
    return any(
        line.lstrip().startswith("#") and "budget: breadth" in line for line in head
    )


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("junit", help="pytest's junit report (-o junit_family=xunit1)")
    parser.add_argument(
        "--print-only", action="store_true", help="print the times, never fail"
    )
    args = parser.parse_args(argv)

    unit = budget("TEST_BUDGET_UNIT_S")
    integration = budget("TEST_BUDGET_INTEGRATION_S")
    run = budget("TEST_BUDGET_RUN_S")
    globs = os.environ.get("CI_INTEGRATION_GLOB", "").split() or [
        DEFAULT_INTEGRATION_GLOB
    ]

    times = file_times(args.junit)
    over: list[str] = []
    print(
        f"test budgets: unit {unit:g} s, integration {integration:g} s, run {run:g} s"
    )
    slowest = sorted(times.items(), key=lambda item: (-item[1], item[0]))
    for position, (path, t) in enumerate(slowest):
        is_integration = any(fnmatch.fnmatchcase(path, g) for g in globs)
        kind = "integration" if is_integration else "unit"
        limit = integration if is_integration else unit
        exempt = is_breadth(path)
        if position < SHOWN:
            note = f"{kind}, breadth: exempt" if exempt else kind
            print(f"  {t:.2f} s  {path}  ({note})")
        if t > limit and not exempt:
            over.append(f"{t:.2f} s > {limit:g} s  {path}")
    total = round(sum(times.values()), 3)
    if total > run:
        over.append(f"run: {total:.2f} s > {run:g} s")

    for line in over:
        print(f"OVER  {line}")
    if not over:
        print(f"within budget ({len(times)} files, {total:.2f} s of {run:g} s)")
        return 0
    if args.print_only:
        print("over budget: printed, not enforced here")
        return 0
    return 1


if __name__ == "__main__":
    sys.exit(main())
