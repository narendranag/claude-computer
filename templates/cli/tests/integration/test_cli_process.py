"""Integration tests: the command run as a real process, the way a person runs it (docs/TESTING.md)."""

import json
import subprocess
import sys

RUN = "import sys; from __PKG__ import main; sys.exit(main())"


def run_cli(*args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, "-c", RUN, *args],
        capture_output=True,
        text=True,
        check=False,
    )


def test_prints_json_on_stdout_and_exits_zero() -> None:
    done = run_cli("--json", "Ada")
    assert done.returncode == 0
    assert json.loads(done.stdout) == {"greeting": "Hello, Ada"}
    assert done.stderr == ""


def test_a_bad_option_is_exit_two_with_usage_on_stderr() -> None:
    done = run_cli("--bogus")
    assert done.returncode == 2
    assert done.stdout == ""
    assert done.stderr.startswith("usage:")


def test_help_names_the_json_flag() -> None:
    done = run_cli("--help")
    assert done.returncode == 0
    assert "--json" in done.stdout
