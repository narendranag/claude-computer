# The console

The console is a few local pages over the files claude-computer already keeps (`docs/CONTRACTS.md`): your brains, their tasks and dashboards, the notes `notify` has logged, and the last `map-check`. It runs on your Mac only, owns no data and, in this release, only reads. If it is not running, nothing is lost: every dashboard is still a plain file and every command still works.

```text
console open              start it if it is not running, then open Home
console open tasks/site   open one page: home, dashboards, tasks, mac, dashboards/<brain>, tasks/<brain>
console serve             run it in the foreground (Ctrl-C stops it)
console state [--json]    print what the pages are built from, with no server
console stop              stop the server that `serve` or `open` started
```

The address is `http://127.0.0.1:8790/`. Set `CC_CONSOLE_PORT` to use another port.

## What each page shows

Every block names where its data comes from. When that file is not readable, the block shows why instead of data, with one of the five statuses from `docs/CONTRACTS.md`: `missing`, `stale`, `broken` or `newer`. A check that has not run is shown as not checked, never as zero or as a pass.

| Page              | Address               | Shows                                                                                                                                                                                                                                                                             |
| ----------------- | --------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Home              | `/`                   | What is waiting on you, each brain's Now tasks and dashboard, your links, the last 10 notes and one line for This Mac.                                                                                                                                                            |
| Dashboards        | `/dashboards`         | Every brain's dashboard, grouped as waiting on you, live (updated in the last 36 hours) and earlier. A dashboard that cannot be read is listed under "Could not be read", and a brain with none under "No dashboard".                                                             |
| One dashboard     | `/dashboards/<brain>` | That brain's `.dashboard/index.html`, exactly as `dashboard` wrote it.                                                                                                                                                                                                            |
| Tasks             | `/tasks`              | Each brain with its counts.                                                                                                                                                                                                                                                       |
| One brain's tasks | `/tasks/<brain>`      | Now, Next, Later and Done as four columns, read only, with the file's SHA-256 (the checksum an editor will use to refuse a stale save). Up to 200 tasks are listed per column; the rest are counted. A line the parser did not understand is counted, and `tasks check` names it. |
| This Mac          | `/mac`                | The machine record's front matter and its `(checked)` sections, and the last `map-check`: drift per section, security failures, how many sections ran and any that could not be checked.                                                                                          |
| The collection    | `/state.json`         | What the pages are built from, as JSON. It is what `console state --json` prints.                                                                                                                                                                                                 |

### Home

- **Waiting on you.** The open questions in every brain's dashboard, the ones that need an answer first, each with its proposed default. A question whose default was already applied, one that is answered and one that is parked is not listed; parked ones are counted in a line. A dashboard that cannot be read is named, so an empty list is never an unchecked one. There are no buttons yet: actions arrive in the next release, and for now you answer in the brain's own session.
- **Now.** For each brain, the open tasks in its `## Now` section and its dashboard's title, progress and last update.
- **Links.** The `[[console.link]]` tables in your instance's `instance.toml`:

  ```toml
  [[console.link]]
  name = "Docs"
  url = "https://example.com/docs"
  ```

  Only `http` and `https` addresses are shown. A link with any other scheme, or without a name, is left out and reported.

- **Latest notes.** The last 10 lines of the `notify` log, newest first, with urgent ones marked.
- **This Mac.** One line from `summary/map-check.json`: drift, security and how long ago it ran. `map-check` writes that file at the end of a run on this Mac, fresh for a day. Without it the line says the Mac is not checked.

## Make Home your start page

The console cannot change your browser's settings, so you do this once, by hand. Use `http://127.0.0.1:8790/` (or the address `console open` prints if you changed the port). `console open` prints a reminder the first time it runs and never again.

The page only loads while the server is running, so start it with `console open` after you log in.

- **Safari.** Safari menu, Settings, General. Type the address in "Homepage". Set "New windows open with" and "New tabs open with" to "Homepage".
- **Chrome.** Settings, "On startup", "Open a specific page or set of pages", "Add a new page". For the Home button, Settings, Appearance, turn on "Show home button" and enter the address. Chrome has no setting for the new tab page itself.
- **Firefox.** Settings, Home, "Homepage and new windows", "Custom URLs", and paste the address. Firefox's new tab page stays its own unless you add an extension.

## Safety

- **This Mac only.** The server binds to `127.0.0.1`. It is not reachable from another machine.
- **Any other `Host` is refused.** A request whose `Host` is not `127.0.0.1:<port>` or `localhost:<port>` gets 421. This stops a web page on another site from reaching the console through a DNS name that points back to your Mac.
- **Read only.** Every method except GET and HEAD gets 405.
- **No cross-origin access.** The server sends no CORS headers, so another site's scripts cannot read its pages.
- **A strict Content-Security-Policy.** No outside source of any kind, no inline script, and inline style only by its hash. Each page also sends `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`, `X-Frame-Options: DENY` and `Cache-Control: no-store`. A dashboard page keeps its own policy; the header says the same thing by the hash of its own script and style.
- **A brain is found only by name.** `/tasks/<brain>` and `/dashboards/<brain>` look the name up in the registry (your instance and `brains.toml`). No path from a URL is ever opened, and a dashboard page that is a link leading out of the brain's folder is not served.
- **Your words are escaped.** Question text, task text and notes are shown as text, never as markup.
- **No data of its own.** The server writes only its pid file, its log and a one-time marker in `$CC_STATE`, and never to your brains or your instance.

## Files

| File                                | What                                                            |
| ----------------------------------- | --------------------------------------------------------------- |
| `$CC_STATE/console.pid`             | the pid and port of the server `serve` or `open` started        |
| `$CC_STATE/console.log`             | what a server started by `open` printed, replaced at each start |
| `$CC_STATE/console-start-page-hint` | a marker: the start-page reminder has been shown                |
| `$CC_STATE/summary/map-check.json`  | written by `map-check`; read by Home and This Mac               |

## For tests

`CC_CONSOLE_OPENER` replaces the browser command `open` runs (it gets the URL as its last argument) and `CC_CONSOLE_NOW` replaces the clock with an ISO time. `tests/console.sh` uses both, a random port and a throwaway instance, so it never opens a browser.
