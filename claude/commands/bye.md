---
description: Close this session so the next one resumes cleanly: record, commit, push, check
argument-hint: "[anything to note for next time]"
---

I'm closing this session. $ARGUMENTS

Leave this brain so a fresh session, with none of this conversation, picks up exactly where we are. Do it now, within the usual limits: nothing destructive, no force-push, nothing published or sent.

1. **Record what only this conversation knows.**
   - `TASKS.md`: tick what is done (`✅ <date>`), add new tasks under the right section, put deferred ones under `## Later`, and write `- [ ] **Resume here:** <the next concrete step, with file paths, and what is half done>` as the first line under `## Now`, replacing any older one. If nothing is open, leave no Resume line. Run `tasks check` on the file.
   - `DECISIONS.md`: each decision made today, as `- [<host>] [YYYY-MM-DD] <decision> — <why>`.
   - Facts the next session needs (how something works, a gotcha, where a thing lives) go in `CLAUDE.md` or `docs/`.
   - If this session changed this Mac (an install, a service, a port, a scheduled job, a key), update `$CC_HOME/machines/<host>.md`.
   - A dashboard for this task gets its final state with `dashboard task|blocker|deliverable`. Questions still waiting on me go on it with `dashboard question`, with your proposed default.
   - Background work you started (a job, a server) is stopped if it is yours and safe to stop; otherwise it goes in the Resume line.
2. **Commit and push** this repo, and any repo nested in it that this session touched, in small conventional commits. Push only where this brain's own rules allow it: in a repo another session commits to, leave the edits and say so in the Resume line. A refused push (hook, conflict, CI gate) is fixed at its cause, never with `--no-verify` or a force-push; if you can't fix it, it goes in the Resume line.
3. **Check.** Run `bye-check` from the brain's root, fix what it lists and run it again until it says `clean`. When something should stay as it is (a stash I want kept, a repo with no remote by design), say why instead of forcing it clean. Then run `bye-check --json --save` once, which records how this session ended.
4. **Report** in five lines or fewer: what was recorded, what was pushed, and the Resume line word for word. Then stop; I'll exit.
