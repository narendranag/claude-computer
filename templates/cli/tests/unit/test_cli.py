"""Unit tests: `main` called in-process. Literal expected values, one behaviour each (docs/TESTING.md)."""

import json
import re

import pytest

from __PKG__ import main, package_version


@pytest.mark.parametrize(
    ("argv", "expected"),
    [
        ([], "Hello, world\n"),
        (["Ada"], "Hello, Ada\n"),
        (["世界"], "Hello, 世界\n"),
        (["Ada Lovelace"], "Hello, Ada Lovelace\n"),
    ],
)
def test_greets(
    argv: list[str], expected: str, capsys: pytest.CaptureFixture[str]
) -> None:
    assert main(argv) == 0
    assert capsys.readouterr().out == expected


def test_json(capsys: pytest.CaptureFixture[str]) -> None:
    assert main(["--json"]) == 0
    assert json.loads(capsys.readouterr().out) == {"greeting": "Hello, world"}


def test_json_escapes_what_needs_escaping(capsys: pytest.CaptureFixture[str]) -> None:
    assert main(["--json", 'Ada "the first"']) == 0
    assert capsys.readouterr().out == '{"greeting": "Hello, Ada \\"the first\\""}\n'


def test_unknown_option_exits_with_usage_error(
    capsys: pytest.CaptureFixture[str],
) -> None:
    with pytest.raises(SystemExit) as stop:
        main(["--bogus"])
    assert stop.value.code == 2
    assert "unrecognized arguments: --bogus" in capsys.readouterr().err


def test_version_prints_the_package_version(
    capsys: pytest.CaptureFixture[str],
) -> None:
    with pytest.raises(SystemExit) as stop:
        main(["--version"])
    assert stop.value.code == 0
    assert capsys.readouterr().out == f"{package_version()}\n"


def test_package_version_is_a_version_or_unknown() -> None:
    assert re.fullmatch(r"unknown|\d+\.\d+\.\d+.*", package_version())
