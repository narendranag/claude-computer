"""A command-line tool: arguments in, a result out, nothing else."""

import argparse
import json
from importlib.metadata import PackageNotFoundError, version


def package_version() -> str:
    try:
        return version(__name__)
    except PackageNotFoundError:  # run from a source tree that was never installed
        return "unknown"


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", action="version", version=package_version())
    parser.add_argument("--json", action="store_true", help="print the result as JSON")
    parser.add_argument("who", nargs="?", default="world", help="who to greet")
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    greeting = f"Hello, {args.who}"
    print(json.dumps({"greeting": greeting}) if args.json else greeting)
    return 0
