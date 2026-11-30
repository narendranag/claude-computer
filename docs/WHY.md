# Why I built this

It began about a year ago in a chat window. Claude already had projects, and it did not take me long to see how much was missing from a proper workflow: GitHub, CI, deployments.

For a while I went with the infrastructure Claude suggested, Vercel and Neon among it. Then I got a couple of bills that were way too much, and decided to switch my brain back on.

## Floppies and clock cycles

I learnt to code in the 90s, when there was never enough memory, disk space (think floppies) or clock cycles, and the internet didn't exist. The shortage came back with language models, in new units. A context window is working memory, and the tokens are the clock cycles, paid for in time and, on a bill, in money. So the habits of the 90s map straight across: load only what the task needs, keep the rest on disk until it is called for, and know what every instruction costs.

So I went back to my roots. A terminal-first workflow that takes advantage of CLI tools. Infrastructure on Cloudflare, which gives me memory, compute, deep storage, domains and the edge for essentially nothing. And brutal context management and scoping, which mattered all the more because I work across many projects, personal and professional, and wanted one way of working for all of them.

## Jeeves stands down

I explored teams of named agents; Jeeves and his team of Wodehousian characters lasted for a while. I explored second brains, which promised a lot and slowed everything down. In the currency that matters, the household was dear: every task paid for a brief written, the brief read and the deliverable read back, and each persona had to be carried in every context that used it.

Some of it survived. Secrets still live in one store encrypted with SOPS and age, and the main session still hands work to subagents and reviews what comes back, but none of them has a name. One choice was reversed. The household kept its state in a database; claude-computer has none. Everything you look at is a view over plain files that tools write, so if the console is not running, nothing is lost.

## A brain in every repo

Then I realised I already had an organising principle: GitHub repos. Every repo holds a complete idea, and the incomplete work that goes with it. So why not build a brain into each one, a Claude instance that understands that repo? A brain is scoping in its plainest form: a session opened in a repo reads the global rules and that repo's own, and nothing of the others.

Around the brains went what the earlier experiments had taught me. A system-wide set of rules that every brain follows. Hooks and CLI tools, so that no brain spends context or tokens on mechanical things. Deploy is just deploy. Those lessons are the [nine principles](principles/), a page each.

The rules are written as if memory were short, because it is. Context windows will grow, as memory did, but the work grows to fill whatever there is, so the window is treated as short whatever its size. A brain asks for the summary of a command before its detail, and reads a skill only when the task calls for it. Memory that short is also volatile, so everything the next session needs is written down before this one ends, starting with the Resume line in each `TASKS.md`. And Claude asks by consequence: before anything destructive, anything that touches credentials, spends money or publishes, and about nothing else, because a prompt that is nearly always "yes" trains you to approve without reading.

## The homepage and after

The last piece of the jigsaw was the browser's homepage, as a dashboard. It started simple and has evolved a great deal; the `homepage` pack is a version of it.

After it came interfaces of my own: project management, a content manager for a blog, a library of explorations run by an agent, and an error tracker. All of them rest on the same rules: GitHub, Cloudflare, CLI tools and interfaces in the browser.
