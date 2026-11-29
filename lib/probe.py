"""Reader for `fleet-probe` output: a read-only snapshot of a machine in `###SECTION` blocks.

    ###HOST
    name: box1
    probed: 2026-12-01T09:00:00Z
    ###PORTS
    22<TAB>sshd
    ###END

`map-check --probe` and the fleet pack's tools read it with the same code. Text from a probe is data, taken from
another machine: it is only ever compared and written inside backticks, never run.

A section that could not be taken says so with a first line `# not checked: <why>`; `not_checked` returns that
reason, so an empty list is never mistaken for "nothing there".
"""

from __future__ import annotations

import re

SECTIONS = ("HOST", "OS", "HARDWARE", "UPTIME", "DISK", "PORTS", "SERVICES", "JOBS")
_HEADER = re.compile(r"^###([A-Z][A-Z0-9_]*)\s*$")


def parse(text: str) -> tuple[dict[str, list[str]], bool]:
    """(sections, complete): each section's non-empty lines, and whether `###END` was seen.
    Text before the first header is ignored; a section named twice keeps the later one."""
    sections: dict[str, list[str]] = {}
    name: str | None = None
    for raw in text.splitlines():
        line = raw.rstrip("\r\n")
        m = _HEADER.match(line)
        if m:
            if m.group(1) == "END":
                return sections, True
            name = m.group(1)
            sections[name] = []
        elif name is not None and line.strip():
            sections[name].append(line.rstrip())
    return sections, False


def not_checked(sections: dict[str, list[str]], name: str) -> str | None:
    """Why a section could not be used, or None when it was taken."""
    if name not in sections:
        return f"the probe has no {name} section"
    first = sections[name][0] if sections[name] else ""
    if first.startswith("# not checked"):
        return first.partition(":")[2].strip() or "the probe could not take it"
    return None


def fields(sections: dict[str, list[str]], name: str) -> dict[str, str]:
    """`key: value` lines of a section (HOST, OS, HARDWARE) as a dict."""
    out: dict[str, str] = {}
    for line in sections.get(name, []):
        k, sep, v = line.partition(":")
        if sep and not line.startswith("#"):
            out[k.strip()] = v.strip()
    return out


def ports(sections: dict[str, list[str]]) -> dict[str, str]:
    """{port: process} from the PORTS section (`<port><TAB><process>`)."""
    out: dict[str, str] = {}
    for line in sections.get("PORTS", []):
        if line.startswith("#"):
            continue
        port, _, proc = line.partition("\t")
        if port.strip():
            out.setdefault(port.strip(), proc.strip() or "?")
    return out


def jobs(sections: dict[str, list[str]]) -> set[str]:
    """Labels from the JOBS section: launchd agents and daemons, or systemd timers."""
    return {line.strip() for line in sections.get("JOBS", []) if not line.startswith("#")}


def services(sections: dict[str, list[str]]) -> list[str]:
    return [line.strip() for line in sections.get("SERVICES", []) if not line.startswith("#")]


def jobs_heading(sections: dict[str, list[str]]) -> str:
    """The `(checked)` heading the machine record keeps the JOBS under: launchd on macOS, systemd elsewhere."""
    kernel = fields(sections, "OS").get("kernel", "")
    return "launchd jobs" if kernel.startswith("Darwin") else "systemd jobs"
