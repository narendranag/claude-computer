---
name: homepage
description: Set up and explain the console's richer Home and its live sessions page (the homepage pack) — other time zones, working hours, the brains grid and its buttons, search, the calendar, bookmarks and most-visited sites, the /live map of sessions, subagents and messages, usage, and devices. Use whenever the user wants clocks for other places, a calendar or their bookmarks on Home, a view of what every Claude session is doing, a start page, or asks why a block on Home says "not checked", even when the word homepage is not used.
---

# The homepage pack

The pack adds to the console (`console open`, `http://127.0.0.1:8790/`). It adds no tool of its own and no way to change anything: its buttons are the console's own (open a folder, open the editor, open a Claude session), each with the console's Undo or none. Turn it off (`claude-computer pack remove homepage`) and every page reads as before.

## What it shows

| Where        | Block                                                                                                                  | Needs                                       |
| ------------ | ---------------------------------------------------------------------------------------------------------------------- | ------------------------------------------- |
| Home         | Time: this Mac's time, large, the browser's time zone once the page runs, and a strip of other places                  | `[homepage] zones` in instance.toml (below) |
| Home         | Search: filters the brains, links, bookmarks and dashboards on the page; nothing is sent                               | the page script                             |
| Home         | Brains: a monogram, the last commit, the Now count (marked when a dated task is overdue), the dashboard, three buttons | nothing                                     |
| Home         | Calendar: today's events from `gcal today --json`                                                                      | the `google` pack                           |
| Home         | Devices: `tailscale status --json`                                                                                     | the `fleet` pack                            |
| Home         | Bookmarks and most-visited sites, from Chrome (Safari when macOS lets it)                                              | `[homepage] browser_history = true`         |
| `/live`      | Sessions round a hub, grouped by herdr space (else by brain), arcs for messages between sessions, subagents, usage     | herdr or tmux; `ccusage` for the cost       |
| `/live.json` | The same as data                                                                                                       |                                             |

## Set it up

```toml
# instance.toml
[homepage]
zones = [{ label = "London", tz = "Europe/London" }, { label = "Tokyo", tz = "Asia/Tokyo" }]
work_hours = [9, 18]       # optional, local hours of each place, weekdays
browser_history = false    # true reads Chrome's bookmarks and history; see below
```

`tz` is a time zone name (`ls /usr/share/zoneinfo`). A bad entry is left out and named in the Time block.

## Rules

- **Every block names its source and shows a status.** "Not checked: gcal is not set up", "usage unavailable", "not a git repository" are answers, not failures to hide. Never describe a block that says "not checked" as fine, and never fill one in from memory.
- **Browser history is off until the user turns it on.** Setting `browser_history = true` is theirs to decide: it makes the console read Chrome's Bookmarks file and a temporary copy of its History database, read-only, and draw them on this Mac's own page. Nothing is sent anywhere, no favicons are fetched, and the copy is deleted at once. Safari's files sit behind macOS's Full Disk Access; the console never asks for it and says "not readable" instead. Do not turn the flag on, or suggest it for someone else, without the user saying so.
- **Messages between sessions are shown as who wrote to whom, with the one-line summary.** The pack never reads a message body. If asked to show what a session said to another, say it does not and do not look it up in the transcripts.
- **The Claude button opens a session in that brain's folder with a short brief.** It is the console's `session.open`; if Claude already runs there, it says so and opens nothing.
- **The console's safety model is unchanged.** Loopback only, a foreign `Host` gets 421, `POST /act` needs the Origin and token, and the page's one inline script and style are allowed by hash. If a block needs another source (a font, a script, an image from the web), the answer is no.

## When something looks wrong

- The Time strip is missing a place: the zone name is wrong (see the note in the block).
- Calendar says "not set up": run `gcal today` in a terminal; the Google pack's sign-in is the user's step.
- `/live` says "no backend": neither herdr nor tmux is answering. Sessions started in a plain terminal tab are not listed.
- A session shows "subagents and messages not checked": no Claude session file in `~/.claude/sessions/` matches its folder.
- Usage unavailable: `brew install ccusage`, then reload.
