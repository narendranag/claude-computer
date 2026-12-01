# The console

The console is a few local pages over the files claude-computer already keeps (`docs/CONTRACTS.md`): your brains, their tasks, dashboards and activity logs, the notes `notify` has logged, the last `map-check` and the Claude sessions running now. It runs on your Mac only and owns no data. Its buttons each run one command you could have typed yourself, and each shows an Undo. If it is not running, nothing is lost: every dashboard is still a plain file and every command still works.

```text
console open              start it if it is not running, then open Home
console open tasks/site   open one page: home, tasks, sessions, mac, tasks/<brain>, sessions/<brain> and its
                          /board, /plan or /live (and live, with the homepage pack on); the old names
                          dashboards and dashboards/<brain> open sessions and sessions/<brain>/board
console serve [--watch]   run it in the foreground (Ctrl-C stops it); --watch also watches the sessions
console state [--json]    print what the pages are built from, with no server
console stop              stop the server that `serve` or `open` started
console install           run `console serve --watch` at every login (a launchd agent); --dry-run prints it
console uninstall         remove that login job
```

The address is `http://127.0.0.1:8790/`. Set `CC_CONSOLE_PORT` to use another port.

## What each page shows

Every block names where its data comes from. When that file is not readable, the block shows why instead of data, with one of the five statuses from `docs/CONTRACTS.md`: `missing`, `stale`, `broken` or `newer`. A check that has not run is shown as not checked, never as zero or as a pass.

| Page              | Address                              | Shows                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| ----------------- | ------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Home              | `/`                                  | What is waiting on you, each brain's Now tasks and dashboard, your links, the last 10 notes and one line for This Mac.                                                                                                                                                                                                                                                                                                                                       |
| Tasks             | `/tasks`                             | Each brain with its counts.                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| One brain's tasks | `/tasks/<brain>`                     | Now, Next, Later and Done as four columns, with the file's SHA-256 (the checksum every task button sends, so a stale page cannot overwrite a newer file). Up to 200 tasks are listed per column; the rest are counted. A line the parser did not understand is counted, and `tasks check` names it.                                                                                                                                                          |
| Sessions          | `/sessions`                          | The brains in play, grouped Working, Waiting on you and Quiet today, with today's cost. See below.                                                                                                                                                                                                                                                                                                                                                           |
| One brain         | `/sessions/<brain>`                  | Its second bar, **Overview** · **Board** · **Plan** · **Live**, and a row of stat tiles on each. See below.                                                                                                                                                                                                                                                                                                                                                  |
| The Board         | `/sessions/<brain>/board`            | That brain's `.dashboard/index.html`, as `dashboard` wrote it, under the console's bars.                                                                                                                                                                                                                                                                                                                                                                     |
| The Plan          | `/sessions/<brain>/plan`             | Its `TASKS.md` as Now, Next and Later, the same data as `activity plan --json`.                                                                                                                                                                                                                                                                                                                                                                              |
| Live              | `/sessions/<brain>/live`             | Its `.activity/events.jsonl` as a timeline, newest first.                                                                                                                                                                                                                                                                                                                                                                                                    |
| Old addresses     | `/dashboards`, `/dashboards/<brain>` | Answer 301 to `/sessions` and `/sessions/<brain>/board`, for a brain in the registry; any other name is 404.                                                                                                                                                                                                                                                                                                                                                 |
| This Mac          | `/mac`                               | The machine record's front matter and its `(checked)` sections, and the last `map-check`: drift per section, security failures, how many sections ran and any that could not be checked. With the `fleet` pack on, also **Machines**: one card per machine in `docs/FLEET.md` with its role, whether the last probe reached it, when, and the drift `fleet check` found in its ports and scheduled jobs (what a probe cannot see is counted as not checked). |
| The collection    | `/state.json`                        | What the pages are built from, as JSON. It is what `console state --json` prints. `/sessions.json`, `/sessions/<brain>/events.json` and `/sessions/<brain>/plan.json` are the data of Sessions, Live and Plan.                                                                                                                                                                                                                                               |

### Home

- **Waiting on you.** The open questions in every brain's dashboard, the ones that need an answer first, each with its proposed default. A question whose default was already applied, one that is answered and one that is parked is not listed; parked ones are counted in a line. A dashboard that cannot be read is named, so an empty list is never an unchecked one. Each question has a text box and the buttons Answer, Accept default (when it has one), Park, Drop and Work on this.
- **Now.** For each brain, the open tasks in its `## Now` section and its dashboard's title, progress and last update, with buttons to open the brain's folder or its editor.
- **Links.** The `[[console.link]]` tables in your instance's `instance.toml`:

  ```toml
  [[console.link]]
  name = "Docs"
  url = "https://example.com/docs"
  ```

  Only `http` and `https` addresses are shown. A link with any other scheme, or without a name, is left out and reported.

- **Latest notes.** The last 10 lines of the `notify` log, newest first, with urgent ones marked.
- **This Mac.** One line from `summary/map-check.json`: drift, security and how long ago it ran. `map-check` writes that file at the end of a run on this Mac, fresh for a day. Without it the line says the Mac is not checked.

## Actions

Every button is one request, `POST /act` with `{"do": NAME, "args": {...}}`, and runs one command from a short list, with an argument list and never a shell. The answer is `{"ok", "message", "undo"}`: the page shows the message in a toast with an Undo button for 10 seconds, and Undo is the inverse action, sent the same way. The buttons need the page's script; without it the pages read the same and the buttons stay hidden. Whatever a button does, you can type:

| Button (action)                          | The command it runs                                 | Its Undo                        |
| ---------------------------------------- | --------------------------------------------------- | ------------------------------- |
| Answer (`question.answer`)               | `questions answer --via console BRAIN ID "TEXT"`    | `question.reopen`               |
| Accept default (`question.accept`)       | `questions accept --via console BRAIN ID`           | `question.reopen`               |
| Drop (`question.drop`)                   | `questions drop --via console BRAIN ID`             | `question.reopen`               |
| Park (`question.park`)                   | `questions park --via console BRAIN ID`             | `question.unpark`               |
| (`question.unpark`)                      | `questions unpark --via console BRAIN ID`           | `question.park`                 |
| (`question.reopen`)                      | `questions reopen BRAIN ID`                         | none                            |
| Add (`tasks.add`)                        | `tasks add BRAIN "TEXT" --section S --sha SHA`      | `tasks.remove`                  |
| Done, Not done (`tasks.done`, `.undone`) | `tasks done BRAIN LINE --sha SHA`, `tasks undone …` | each the other                  |
| To Next, To Later… (`tasks.move`)        | `tasks move BRAIN LINE SECTION --sha SHA`           | `tasks.move` back               |
| Edit (`tasks.edit`)                      | `tasks edit BRAIN LINE "TEXT" --sha SHA`            | `tasks.edit` with the old words |
| (`tasks.remove`)                         | `tasks remove BRAIN LINE --sha SHA`                 | `tasks.add`                     |
| Folder (`open.folder`)                   | `open FOLDER` (`xdg-open` off a Mac)                | none                            |
| Editor (`open.editor`)                   | `code FOLDER`, if `code` is on the PATH             | none                            |
| Work on this (`session.open`)            | `session-open FOLDER "BRIEF"`                       | none                            |

`question.unpark`, `question.reopen` and `tasks.remove` have no button of their own; they are the Undo of another. Nothing else can be asked for: a name that is not in this table gets 400.

- **A brain is a name.** `BRAIN` is a name in the registry (your instance, or `brains.toml`). A path, `.` or an unregistered name is refused before any command runs.
- **A task is a line, and a checksum.** The page sends the SHA-256 of the `TASKS.md` it showed. If the file has changed since, nothing is written and the page says "TASKS.md changed since you opened it; reload". The write changes only that task's lines (through `contracts.tasks_parse`, then an atomic replace) and leaves every other byte as it was. Done ticks the task and stamps today's date but leaves it in its section; move it with the To buttons. An Undo of a move puts the task back in its old section, at the end of it.
- **A question's Undo is `reopen`,** which `questions` allows only until the brain's session has acknowledged the answer. After that, the Undo says so and nothing changes.
- **Typed by hand,** the task commands take `--sha` too, and `--json` prints the new checksum, the line and what the task was, which is what an Undo is made from. Without `--sha` the file is read at once and the line is trusted.

## Sessions

Sessions is one view of the work in play: a list of brains, and a page for each. It replaces the Dashboards page, which `/dashboards` still redirects to.

### The list: `/sessions`

A row per brain, in the first group that fits it:

1. **Working.** A Claude session runs in the brain's folder (from the backend below). The brain with a blocked session comes first.
2. **Waiting on you.** No session runs, and its dashboard has open questions. Most questions first.
3. **Quiet today.** No session, nothing waiting, and its dashboard or activity log was updated today (this computer's local date). The newest first.
4. **Could not be read.** Its dashboard is broken or newer than this release reads, and it fits none of the groups above. A reader's status is never swallowed into "quiet".

A brain in none of these is not listed; a line says how many are quieter. The registry includes your instance's own brain, so it counts there when it has nothing to show. Each row names the brain (a link to its page), the session states (`blocked`, `working`, `idle`, or `state unknown` under tmux), its dashboard's title and progress, the questions waiting, the events logged today, the agents running, and when it last changed. A session in a folder that is no brain is listed under "Outside every brain". Today's cost is read from `ccusage daily --json --offline` when `ccusage` is installed, and kept for 60 seconds; without it the page says "Cost not checked". It is the API-equivalent price of what was used, not a bill.

The running sessions come from the first of these that answers:

1. **herdr**, if `herdr agent list` answers. It knows whether a session is working, blocked or idle.
2. **tmux**, if a tmux server is running. It lists the panes running `claude`; it cannot tell the state, so each is shown as "state unknown" and none as blocked.
3. **none.** The Working group says no backend was found and its tile shows a dash: running sessions are not checked, never an empty list that looks like no sessions. The other groups still come from the dashboards and logs.

### One brain: `/sessions/<brain>`

A second bar sits under the top one: **‹ Sessions**, the brain's name, then four views. A brain is found only by its name in the registry.

- **Overview** (`/sessions/<brain>`). Its open questions, with the same buttons as Home (parked ones are counted, not listed); the last ten events of its log; the sessions running in its folder; the agents running; its dashboard's title, goal and progress, and its blockers. Each block names its file.
- **Board** (`/sessions/<brain>/board`). The brain's `.dashboard/index.html` exactly as `dashboard` wrote it, with only whole elements added: the console's stylesheet in `<head>`, then the two bars and the tiles above the page's own header. A brain with no page, or one whose page is a link out of its folder, gets a page that says so (`dashboard init` starts one).
- **Plan** (`/sessions/<brain>/plan`). `TASKS.md` as Now, Next and Later columns, from the code behind `activity plan --json`: open and ticked tasks, due dates, and any line the parser did not understand as a problem. Done tasks are counted, not listed. Tasks are changed on the Tasks page.
- **Live** (`/sessions/<brain>/live`). `.activity/events.jsonl` as a timeline, newest first. A subagent's `agent-start` and `agent-end` are one entry: its role, model, what it was for and how it ended (`running`, `finished`, `failed`, or `no end logged`, for a start that has had no end for more than six hours). A path in `link` is shown as text, never as an address; a URL is a link. At most 300 entries are shown and the rest counted. `?kind=decision|commit|agent|failed` keeps one kind. A brain with no log says so (`activity now "…"` starts one); a log with lines it could not read is shown as `broken`, with a warning and the lines that could be read, and its tiles are dashes, not counts: the console never presents a partial reading as a total. A time in an event that cannot be placed on this computer's calendar (year 1, year 9999) is never today, and the event sorts by its value.

`/sessions/<brain>/events.json` is the same timeline as JSON (its counts are `null` when the log was not read whole), and `/sessions/<brain>/plan.json` is what `activity plan --json` prints.

### Stat tiles

Every view has a row of tiles: a number and a word, each answering that view's one question. A tile that counts something is a link to it: on the list a filter (`/sessions?show=waiting|working|quiet|agents`), on a brain's page the view or block it counts. A tile whose count was not checked shows a dash and says why in a small line ("no backend", "no log", "log broken", "no TASKS.md", "no dashboard"), never a zero. Only a log read whole gives numbers: a log that is `broken`, newer than this release reads or unreadable counts for nothing, and on the list the agents tile says how many logs it left out ("1 log not read").

| View     | Tiles                                                                          |
| -------- | ------------------------------------------------------------------------------ |
| Sessions | waiting · in play · working · quiet today · agents                             |
| Overview | waiting · open tasks · events today · agents running · blockers                |
| Board    | done · in progress · to do · waiting · blockers                                |
| Plan     | now · next · later · done · problems                                           |
| Live     | events today · decisions today · commits today · agents running · failed today |

Colour means state: a tile is **amber** only for what waits on you (questions, above zero), **red** only for a failure (a blocker, an agent that ended `fail` today, a plan problem), and plain otherwise. A running agent is one with an `agent-start` and no `agent-end`, started in the last six hours.

### The waiting badge

The Sessions tab of the top bar carries an amber count of the open questions across every brain's dashboard, on every page: the number Home's Waiting on you shows. With none, there is no badge; if the dashboards cannot be counted, no number is shown rather than a zero. The count is made on the server for each page, so it needs no script.

**Work on this**, on a task card or a question, opens a session in that brain's folder with a brief built from the text and the brain's name. So can you, with any folder and any brief:

```text
session-open DIR "BRIEF"             a new herdr tab or tmux window running claude in DIR, the brief as its first prompt
session-open DIR - < brief.txt       the brief from standard input
session-open --dry-run DIR "BRIEF"   print the calls, change nothing
```

The brief is one argument of one command, never put through a shell, so quotes, `$( )` and line breaks arrive as written. If Claude already runs in DIR nothing is opened (one session per folder, exit 1). A folder new to Claude Code stops at its trust prompt: `session-open` never answers it, says the brief was not sent, and leaves the tab for you.

### Watch, and the login job

`console serve --watch` also looks at the sessions every 30 seconds. When one has been blocked for 5 minutes it sends `notify --urgent` once, naming the brain and the folder, and not again until that session has been unblocked and blocks anew. Its episodes are kept in `$CC_STATE/console-watch.json`, so a restart does not start the five minutes over. A backend that fails to answer is not read as "no longer blocked".

`console install` writes a launchd agent, `~/Library/LaunchAgents/org.claude-computer.console.plist`, that runs `console serve --watch` at each login, with the PATH and the `CC_*` variables of the shell you ran it from (launchd's own is bare). It starts the console, so Home is there when you open it; it does not restart it if it stops. `console install --dry-run` prints the plist and changes nothing; `console uninstall` removes the job. On a Mac only.

## Homepage

The `homepage` pack (`claude-computer pack add homepage`) gives the console a richer Home and a live page of your Claude sessions. With the pack off, every page reads exactly as described above. The pack adds no action, no POST and no outside source: its buttons are the ones in the table above, and the safety rules below still hold. Every block says where its data comes from and shows `missing`, `stale`, `broken` or "not checked" when the data is not there, never an empty list that looks like a pass.

### Home, with the pack on

| Block                            | Shows                                                                                                                                                                                                                                                                                              | Source                                                  |
| -------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------- |
| Time                             | This Mac's time, large; the browser's own time zone replaces it once the page runs. Under it, each place you list: its time, its UTC offset, day or night (06:00 to 18:00 there) and whether it is inside working hours (weekdays, 09:00 to 18:00 there unless you set `work_hours`).              | the clock, the time zone database, `instance.toml`      |
| Search                           | One box over the brains (names, notes, dashboard titles and goals, Now tasks), your links and, when on, bookmarks and most-visited sites. It hides what does not match, in the page; nothing is sent.                                                                                              | the page itself                                         |
| Brains                           | A card per brain: a monogram, the last commit (`git log -1` in its folder; "not a git repository" is said, not hidden), the Now count with a red "overdue" when a Now task has a 📅 date before today, its dashboard's title, progress and last update, and the buttons Folder, Editor and Claude. | `brains.toml`, `TASKS.md`, `.dashboard/state.json`, git |
| Calendar                         | Today's events, only when the `google` pack is on. A failure is shown as its reason ("gcal is not set up", "gcal today stopped with exit 1: …"), never as "no events".                                                                                                                             | `gcal today --json`                                     |
| Devices                          | Only when the `fleet` pack is on: each tailnet device, its OS, online or offline, direct or relayed, and when an offline one was last seen. "Not checked" without Tailscale.                                                                                                                       | `tailscale status --json`                               |
| Bookmarks and most-visited sites | Only with `browser_history = true` (below).                                                                                                                                                                                                                                                        | Chrome's and Safari's own files                         |

**Folder** and **Editor** are `open.folder` and `open.editor` from the table above. **Claude** is `session.open` with a short brief ("start a session here: read CLAUDE.md and TASKS.md, then tell me what is next"); if Claude already runs in that folder it says so and opens nothing. None adds an action to the allow-list.

Set it up in your instance's `instance.toml`:

```toml
[homepage]
zones = [{ label = "London", tz = "Europe/London" }, { label = "Tokyo", tz = "Asia/Tokyo" }]
work_hours = [9, 18]      # optional
browser_history = false   # optional; see below
```

A zone with no such name in the time zone database, or a label that is empty, is left out and named in the Time block.

#### Bookmarks and most-visited sites

Off unless you set `browser_history = true`. Then, on each load of Home (kept five minutes), the console reads Chrome's `Bookmarks` file and a temporary copy of its `History` database, opened read-only and deleted at once, in every profile (`Default`, `Profile N`); the hosts you visited most are counted from the visit counts. It reads Safari's files only if macOS lets it: they sit behind Full Disk Access, which the console never asks for, so without it the block says "not readable" and why. Only `http` and `https` addresses are shown. Nothing is stored, logged or sent anywhere, no icon or page is fetched, and the page's Content-Security-Policy allows no outside source anyway. Turn the flag off and none of those files is opened.

### Live: `/live`

A map of your Claude sessions, from the same backend as Sessions (herdr, else tmux, else none, said plainly). It is the whole Mac's map; a brain's own Live is the timeline of its activity log, under Sessions.

- **Cards round a hub, clustered.** With herdr, by herdr space (workspace); a session whose space is unknown, and every tmux session, is clustered by brain; a folder in no brain is under "Other folders". A card's colour is its state: working, blocked, idle (tmux cannot tell, so none is blocked).
- **Subagents.** For each session, the subagents it started: `agent-<id>.meta.json` under `~/.claude/projects/<folder>/<sessionId>/subagents/` (type, description, model, finished) and the times of the matching files. Running means not finished and changed in the last three minutes; the finished ones from today are listed, up to five. A session is matched to its files by its folder, through `~/.claude/sessions/<pid>.json`; one that does not match says "subagents and messages not checked".
- **Messages between sessions** are arcs from sender to receiver, with the one-line `summary`. Only the `to` and `summary` of each `SendMessage` call in the last 400 KB of a session's transcript are taken out, for the last 24 hours; a message to one of the session's own subagents is left out, and one to a name that is not a running session is listed without an arc. **No message body is ever read into the page or shown**, and `/live.json` has no field for one.
- **Usage.** Today's API-equivalent cost and tokens and the active five-hour block, from `ccusage daily` and `ccusage blocks --active`, each with `--json --offline`, kept 60 seconds. Without `ccusage`, or when it fails, the block says "usage unavailable" and why. It is a price, not a bill.
- The page reloads itself every 30 seconds while its tab is visible. `/live.json` is the same data.

Slow reads (`gcal`, `ccusage`, `tailscale`) run on a background thread and are kept for a while, so a page waits on one for a few seconds at most; if it has not answered, the block says so and the next load has it.

For the pack's tests, `CC_HOMEPAGE_GCAL`, `CC_HOMEPAGE_TAILSCALE`, `CC_HOMEPAGE_CLAUDE_DIR`, `CC_HOMEPAGE_CHROME_DIR` and `CC_HOMEPAGE_SAFARI_DIR` name stand-ins (a path that does not exist switches that source off) and `CC_HOMEPAGE_TTL` sets how long a slow read is kept, in seconds. `packs/homepage/tests/homepage.sh` uses them with a fake HOME and a throwaway instance, and proves the pack-off pages carry none of its markup.

## Make Home your start page

The console cannot change your browser's settings, so you do this once, by hand. Use `http://127.0.0.1:8790/` (or the address `console open` prints if you changed the port). `console open` prints a reminder the first time it runs and never again.

The page only loads while the server is running, so start it with `console open` after you log in.

- **Safari.** Safari menu, Settings, General. Type the address in "Homepage". Set "New windows open with" and "New tabs open with" to "Homepage".
- **Chrome.** Settings, "On startup", "Open a specific page or set of pages", "Add a new page". For the Home button, Settings, Appearance, turn on "Show home button" and enter the address. Chrome has no setting for the new tab page itself.
- **Firefox.** Settings, Home, "Homepage and new windows", "Custom URLs", and paste the address. Firefox's new tab page stays its own unless you add an extension.

## Safety

- **This Mac only.** The server binds to `127.0.0.1`. It is not reachable from another machine.
- **Any other `Host` is refused.** A request whose `Host` is not `127.0.0.1:<port>` or `localhost:<port>` gets 421. This stops a web page on another site from reaching the console through a DNS name that points back to your Mac.
- **Pages only read.** Every method except GET and HEAD gets 405, and `/act` takes POST alone.
- **`/act` is for the console's own pages.** A request needs, in this order: an `Origin` header that is exactly the console's own address (`http://127.0.0.1:<port>` or `http://localhost:<port>`, as the request's `Host` says), else 403; an `X-Console-Token` that matches the token made at each start, else 403; `Content-Type: application/json`, else 415; and a body of 64 KB or less, else 413. The token is 64 random hex characters, kept in `$CC_STATE/console.token` (mode 0600) and put into each page; a script of yours can read it from there. An action that is not in the table above is 400.
- **No cross-origin access.** The server sends no CORS headers, so another site's scripts cannot read its pages, and its `Origin` rule stops them posting.
- **A strict Content-Security-Policy.** No outside source of any kind, no inline handler, one inline script and one inline style, each allowed only by its hash. Each page also sends `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`, `X-Frame-Options: DENY` and `Cache-Control: no-store`. The Board keeps the dashboard page's own policy; the header says the same thing by the hash of its script and of each style block, the page's and the console's.
- **A brain is found only by name.** `/tasks/<brain>`, `/sessions/<brain>` and `/dashboards/<brain>` look the name up in the registry (your instance and `brains.toml`). No path from a URL is ever opened, and a dashboard page that is a link leading out of the brain's folder is not served.
- **Your words are escaped.** Question text, task text and notes are shown as text, never as markup.
- **No data of its own.** The server writes only its pid file, its token, its log, the watch's episodes and a one-time marker in `$CC_STATE`. What a button changes, a command changes: a brain's `TASKS.md` or `.dashboard/state.json`, through the tools that own them.

## Files

| File                                | What                                                             |
| ----------------------------------- | ---------------------------------------------------------------- |
| `$CC_STATE/console.pid`             | the pid and port of the server `serve` or `open` started         |
| `$CC_STATE/console.token`           | the token `/act` requires, made at each start, mode 0600         |
| `$CC_STATE/console.log`             | what a server started by `open` printed, replaced at each start  |
| `$CC_STATE/console-watch.json`      | the blocked sessions `--watch` has seen, and whether it told you |
| `$CC_STATE/console-login.log`       | what the login job printed                                       |
| `$CC_STATE/console-start-page-hint` | a marker: the start-page reminder has been shown                 |
| `$CC_STATE/summary/map-check.json`  | written by `map-check`; read by Home and This Mac                |
| `$CC_STATE/summary/fleet.json`      | written by `fleet add` and `fleet check`; read by This Mac       |

## For tests

`CC_CONSOLE_OPENER` replaces the browser command `open` runs (it gets the URL as its last argument, and the folder for the Folder button) and `CC_CONSOLE_NOW` replaces the clock with an ISO time; "today" is the local date of this computer, so a test sets `TZ` too. `CC_CONSOLE_EDITOR` replaces `code`, `CC_CONSOLE_WATCH_EVERY` the 30 seconds, and `CC_CONSOLE_LAUNCHCTL` launchctl. `CC_SESSIONS_HERDR`, `CC_SESSIONS_TMUX`, `CC_SESSIONS_CCUSAGE` and `CC_SESSIONS_CLAUDE` are paths to stand-ins for those tools (a path that does not exist switches the tool off). `tests/console.sh`, `tests/tasks-write.sh` and `tests/session-open.sh` use them, random ports and a throwaway instance, so no test opens a browser or runs a real herdr, tmux, claude or launchctl.
