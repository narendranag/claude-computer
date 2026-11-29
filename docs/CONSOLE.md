# The console

The console is a few local pages over the files claude-computer already keeps (`docs/CONTRACTS.md`): your brains, their tasks and dashboards, the notes `notify` has logged, the last `map-check` and the Claude sessions running now. It runs on your Mac only and owns no data. Its buttons each run one command you could have typed yourself, and each shows an Undo. If it is not running, nothing is lost: every dashboard is still a plain file and every command still works.

```text
console open              start it if it is not running, then open Home
console open tasks/site   open one page: home, dashboards, tasks, sessions, mac, dashboards/<brain>, tasks/<brain>
console serve [--watch]   run it in the foreground (Ctrl-C stops it); --watch also watches the sessions
console state [--json]    print what the pages are built from, with no server
console stop              stop the server that `serve` or `open` started
console install           run `console serve --watch` at every login (a launchd agent); --dry-run prints it
console uninstall         remove that login job
```

The address is `http://127.0.0.1:8790/`. Set `CC_CONSOLE_PORT` to use another port.

## What each page shows

Every block names where its data comes from. When that file is not readable, the block shows why instead of data, with one of the five statuses from `docs/CONTRACTS.md`: `missing`, `stale`, `broken` or `newer`. A check that has not run is shown as not checked, never as zero or as a pass.

| Page              | Address               | Shows                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| ----------------- | --------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Home              | `/`                   | What is waiting on you, each brain's Now tasks and dashboard, your links, the last 10 notes and one line for This Mac.                                                                                                                                                                                                                                                                                                                                       |
| Dashboards        | `/dashboards`         | Every brain's dashboard, grouped as waiting on you, live (updated in the last 36 hours) and earlier. A dashboard that cannot be read is listed under "Could not be read", and a brain with none under "No dashboard".                                                                                                                                                                                                                                        |
| One dashboard     | `/dashboards/<brain>` | That brain's `.dashboard/index.html`, exactly as `dashboard` wrote it.                                                                                                                                                                                                                                                                                                                                                                                       |
| Tasks             | `/tasks`              | Each brain with its counts.                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| One brain's tasks | `/tasks/<brain>`      | Now, Next, Later and Done as four columns, with the file's SHA-256 (the checksum every task button sends, so a stale page cannot overwrite a newer file). Up to 200 tasks are listed per column; the rest are counted. A line the parser did not understand is counted, and `tasks check` names it.                                                                                                                                                          |
| Sessions          | `/sessions`           | The Claude sessions running now, grouped by brain, blocked first, with today's cost. See below.                                                                                                                                                                                                                                                                                                                                                              |
| This Mac          | `/mac`                | The machine record's front matter and its `(checked)` sections, and the last `map-check`: drift per section, security failures, how many sections ran and any that could not be checked. With the `fleet` pack on, also **Machines**: one card per machine in `docs/FLEET.md` with its role, whether the last probe reached it, when, and the drift `fleet check` found in its ports and scheduled jobs (what a probe cannot see is counted as not checked). |
| The collection    | `/state.json`         | What the pages are built from, as JSON. It is what `console state --json` prints.                                                                                                                                                                                                                                                                                                                                                                            |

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

`/sessions` lists the Claude sessions running now, from the first of these that answers:

1. **herdr**, if `herdr agent list` answers. It knows whether a session is working, blocked or idle.
2. **tmux**, if a tmux server is running. It lists the panes running `claude`; it cannot tell the state, so each is shown as "state unknown" and none as blocked.
3. **none.** The page says no backend was found, never an empty list that looks like no sessions.

Sessions are grouped by the brain whose folder is the nearest at or above the session's folder, blocked ones first; a folder in no brain is under "Other folders". Today's cost is read from `ccusage daily --json --offline` when `ccusage` is installed, and kept for 60 seconds; without it the page says "Cost not checked". It is the API-equivalent price of what was used, not a bill.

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
- **A strict Content-Security-Policy.** No outside source of any kind, no inline handler, one inline script and one inline style, each allowed only by its hash. Each page also sends `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`, `X-Frame-Options: DENY` and `Cache-Control: no-store`. A dashboard page keeps its own policy; the header says the same thing by the hash of its own script and style.
- **A brain is found only by name.** `/tasks/<brain>` and `/dashboards/<brain>` look the name up in the registry (your instance and `brains.toml`). No path from a URL is ever opened, and a dashboard page that is a link leading out of the brain's folder is not served.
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

`CC_CONSOLE_OPENER` replaces the browser command `open` runs (it gets the URL as its last argument, and the folder for the Folder button) and `CC_CONSOLE_NOW` replaces the clock with an ISO time. `CC_CONSOLE_EDITOR` replaces `code`, `CC_CONSOLE_WATCH_EVERY` the 30 seconds, and `CC_CONSOLE_LAUNCHCTL` launchctl. `CC_SESSIONS_HERDR`, `CC_SESSIONS_TMUX`, `CC_SESSIONS_CCUSAGE` and `CC_SESSIONS_CLAUDE` are paths to stand-ins for those tools (a path that does not exist switches the tool off). `tests/console.sh`, `tests/tasks-write.sh` and `tests/session-open.sh` use them, random ports and a throwaway instance, so no test opens a browser or runs a real herdr, tmux, claude or launchctl.
