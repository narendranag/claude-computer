# Fleet

The machines this instance manages besides the Mac you are on, what each is for and how to reach it. A machine that is not listed here is out of scope: nothing probes it, checks it or changes it until you add it.

`fleet add <host> --role "<what it is for>"` adds a row and writes the machine's record in `machines/`; `fleet list` and `fleet check` read it. Edit a row by hand when a role changes.

## Machines

| Machine | For | How to reach it |
| ------- | --- | --------------- |

## Rules

- **The ssh user comes from `~/.ssh/config`,** one `Host` entry per machine. A tool is given the alias and nothing else; the user is never guessed and never tried in a loop of candidates.
- **A probe only reads.** `fleet-probe <alias>` sends one fixed script to `sh -s` on the other side and installs nothing.
- **One writer per record.** `machines/<host>.md` is changed by the session that owns it: this Mac for a headless box, the machine itself otherwise. Another session reads it and asks.
- **After you change a machine** (an install, a service, a port, a scheduled job), update its record in the same session, and copy it onto a headless box if it keeps one.
- **Date what a probe told you.** A fact in a record says which day it was probed (`probe 2026-12-01`); a record older than the change it describes is a bug.
