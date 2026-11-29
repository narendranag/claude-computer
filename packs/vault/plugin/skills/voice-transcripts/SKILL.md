---
name: voice-transcripts
description: How audio becomes vault notes — transcribing a file, URL or podcast with macparakeet-cli, where meeting recordings and short dictation land, and what `transcripts-sync` does. Use when asked to transcribe, record or dictate anything, or to process a meeting recording.
---

- **Files, URLs and podcasts** go straight into the vault: `macparakeet-cli transcribe <input> --no-history --output-dir ~/vault/inbox/transcripts --format transcript` (`--podcast "<show> <episode>"` for podcast search). `--no-history` keeps them out of MacParakeet's database, so `transcripts-sync` never exports them twice.
- **Meetings** recorded in the MacParakeet app arrive on their own: `transcripts-sync` exports each completed one to `~/vault/inbox/transcripts/`. Process them with `/transcripts`.
- **Short dictation** goes straight into `~/vault/inbox/quick.md` — no script.
