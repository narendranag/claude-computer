---
name: telegram
description: Tell the user something on their phone with the telegram pack — `notify --urgent "text"` for a message that must reach them now, `tg-send` for a plain Telegram message. Use when a long job finishes, when you are blocked and waiting on the user, or when something broke that they must act on.
---

# Telegram

The pack makes `notify --urgent` reach the user's phone. It is a channel of `notify`, so the message is logged first and a Telegram that is down never fails the call.

- **Say it with `notify`**, not `tg-send`: `notify --urgent "build is red on main"`. Without `--urgent` it only goes to the log. Use `--urgent` when you are blocked on the user or something broke that they must act on; a long job that finished is a plain `notify`.
- **`tg-send "text"`** sends one message straight away, prefixed with this Mac's name; `tg-send --dry-run "text"` prints what it would send and needs no secrets. Piped text works too: `long-job 2>&1 | tail -20 | tg-send`.
- Plain text only: no secrets, no file contents. Telegram cuts a message at 4,096 characters.
- If `tg-send` exits 5, the secrets are not set: tell the user to run the `secrets set telegram.token` and `secrets set telegram.chat_id` commands from `claude-computer pack doctor telegram`. Never read or set them yourself.
