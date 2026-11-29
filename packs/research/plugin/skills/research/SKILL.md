---
name: research
description: Look something up on the web with the research pack's tools — tavily for a quick answer with sources, exa for pages like a given one or a topic by meaning, firecrawl to read one page as markdown, browse for a page that needs a real browser or a login. Use whenever a task needs a fact, a source or a page from the internet, and before any search that could cost credit.
---

# Research

Four tools, each answering `--help`. Pick by the job, cheapest first.

| Job                                                      | Tool              |
| -------------------------------------------------------- | ----------------- |
| A fact, a recent event, "what is X": an answer and links | `tavily "query"`  |
| Pages about a topic by meaning, or like a given page     | `exa "query"`     |
| One known URL as clean markdown                          | `firecrawl <url>` |
| A page that needs JavaScript, a login or a screenshot    | `browse <url>`    |

- Start with `tavily`. Move to `exa` when keywords miss and the idea is what matters. Use `firecrawl` once you have the URL, and `browse` only when `firecrawl` returns a teaser, nothing or a login wall.
- `--json` returns the raw response when you need to parse it. Markdown, the default, is what you read.
- `browse --profile NAME` uses a logged-in browser profile. Only the person logs in (`browse --login NAME <url>`); never read or copy a profile.

## What costs money

`tavily`, `exa` and `firecrawl` spend API credit on the person's key. A free tier covers ordinary use; these do not, so ask first and say roughly how many calls you mean:

- `tavily --depth advanced`, and any `-n` above 10.
- A batch: more than a handful of searches or pages in a row, or a loop over a list of URLs.
- Anything repeated "to be thorough". One good query beats five similar ones.

`browse` is free: it runs on this Mac.

## When a tool says a key is missing

Exit 5 means the secret is not set. Tell the person the exact command, `secrets set tavily.api_key` (or `exa.api_key`, `firecrawl.api_key`), which they run themselves. Never read the secrets store or paste a key anywhere. `claude-computer pack doctor research` shows what is missing.

## Results

Cite the URL for every fact taken from a page. Say so when a page could not be read, instead of filling the gap from memory.
