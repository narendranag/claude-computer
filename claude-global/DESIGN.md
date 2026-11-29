# DESIGN.md — the default design

A neutral starter for everything this system builds that people look at. Replace the values with your own when you have a look of your own; keep the token names, so every page that uses them follows.

## When it applies

- **Default for anything people look at:** web apps, sites, admin and internal pages, dashboards, reports, HTML documents, artifact pages, the HTML of an email, a tool's HTML output.
- **A repo's own `DESIGN.md` wins.** Read it first. For anything it covers, it replaces this file; for anything it leaves out, this file still applies. A client's or partner's brand lives in that repo's `DESIGN.md`, never here.
- **Your words win over both.** If you ask for a different look for one thing, build that.
- `bin/dashboard` renders its one fixed page from these tokens. `tests/design.sh` checks that the page's stylesheet (`lib/dashboard/style.css`) defines the same values as the table below and that every text pair named in it reads at 4.5:1 or better. Change a value here and in the stylesheet together.

## The idea

A quiet working surface. Neutrals carry the page; colour is kept for **state**: green is working or fine, amber needs you, red is down or failed, grey is idle. There is no accent colour. Type is the system's own sans, small and dense on a desktop, larger on a phone. Cards sit on a slightly darker page with a soft shadow. Nothing decorates; everything moves for a reason.

## Tokens

Define these as CSS custom properties on `:root`, and the dark set inside `@media (prefers-color-scheme: dark)`. Use the variables, never the hex values, in components. A dash in the Dark column means the same as Light.

| Token         | Light                                                         | Dark                                                          | For                                     |
| ------------- | ------------------------------------------------------------- | ------------------------------------------------------------- | --------------------------------------- |
| `--bg`        | `#f4f4f5`                                                     | `#111113`                                                     | the page                                |
| `--canvas`    | `#fafafa`                                                     | `#18181b`                                                     | a large inset surface (a board, a map)  |
| `--card`      | `#ffffff`                                                     | `#1c1c1f`                                                     | cards, tiles, buttons, inputs           |
| `--soft`      | `#ececee`                                                     | `#26262a`                                                     | quiet fills, tracks, hover              |
| `--ink`       | `#18181b`                                                     | `#ececef`                                                     | text                                    |
| `--ink-2`     | `#3f3f46`                                                     | `#c8c8ce`                                                     | secondary body text                     |
| `--muted`     | `#62626a`                                                     | `#93939b`                                                     | labels, meta, times                     |
| `--faint`     | `#a1a1aa`                                                     | `#55555c`                                                     | separators in text, empty rings         |
| `--line`      | `#d9d9de`                                                     | `#2c2c31`                                                     | borders, rules                          |
| `--rule-soft` | `#ededf0`                                                     | `#2a2a2e`                                                     | rules inside a card                     |
| `--green`     | `#3aa76d`                                                     | `—`                                                           | working, ok, done                       |
| `--green-ink` | `#2f6b4a`                                                     | `#7fcf9f`                                                     | green text                              |
| `--amber`     | `#e0a020`                                                     | `—`                                                           | waiting on you, stale, focus ring       |
| `--amber-bg`  | `#fbf3dc`                                                     | `#3a2f12`                                                     | a banner's or alert's fill              |
| `--amber-ink` | `#8a5f0c`                                                     | `#f0cf7a`                                                     | text on `--amber-bg`                    |
| `--red`       | `#b8403a`                                                     | `#e06a5e`                                                     | down, failed, destructive               |
| `--blue`      | `#2b65a8`                                                     | `#6aa3e0`                                                     | links in running text only              |
| `--grey`      | `#a1a1aa`                                                     | `#5a5a61`                                                     | idle, unknown                           |
| `--sans`      | `system-ui, -apple-system, "Segoe UI", Roboto, sans-serif`    | `—`                                                           | all text                                |
| `--mono`      | `ui-monospace, "SF Mono", Menlo, Consolas, monospace`         | `—`                                                           | code, paths, terminal text              |
| `--shadow`    | `0 1px 2px rgba(0,0,0,.08), 0 2px 8px rgba(0,0,0,.05)`       | `0 1px 2px rgba(0,0,0,.4), 0 2px 8px rgba(0,0,0,.3)`        | cards                                   |
| `--shadow-pop`| `0 4px 14px rgba(0,0,0,.12)`                                  | `0 4px 14px rgba(0,0,0,.45)`                                  | toasts, menus, popovers                 |

**Contrast.** Text is at least 4.5:1 against its background in both themes. The pairs this file stands behind are `--ink`, `--ink-2`, `--muted`, `--green-ink`, `--red` and `--blue` on `--bg` and on `--card`, and `--amber-ink` on `--amber-bg`. `--faint`, `--grey` and the fills are for marks and rules, never for text someone must read.

**Status colours mean state, and only state.** Never use green, amber or red for decoration, for a series in a chart or to make a button stand out.

## Type

One family, `--sans`, everywhere; `--mono` only for code, paths and terminal text. Use `font-variant-numeric: tabular-nums` and `-webkit-font-smoothing: antialiased`.

| Role                         | Desktop                                               | Phone                |
| ---------------------------- | ----------------------------------------------------- | -------------------- |
| Body                         | 14px / 1.45                                           | 16px / 1.45          |
| Page title                   | 26px, weight 600                                      | 22px, weight 650     |
| One big figure (a clock)     | 40px, weight 300, letter-spacing −0.02em, line-height 1 | 32px               |
| Card title                   | 14px, weight 600                                      | 16px, weight 650     |
| Meta, status words, times    | 12px, `--muted`                                       | 13px                 |
| Section head                 | 11px, weight 600, uppercase, letter-spacing 0.14em, `--muted` | 12px         |
| Buttons                      | 13px, weight 600                                      | 16px, weight 600     |

Nothing below 11px. Sentence case everywhere except the uppercase section heads. Truncate one-line labels with an ellipsis (`min-width: 0` on flex children); a long text elsewhere wraps and never overflows its box.

## Shape and space

- **Radius:** 10px for cards, tiles, buttons and inputs; 8px for a banner; 999px for pills.
- **Borders:** 1px `--line`. A card on `--bg` takes `--shadow` as well.
- **Spacing:** a 4px grid. Gaps of 6–8px inside a card, 12–20px between blocks, 24px page gutters on a desktop, 16px on a phone.
- **Width:** content up to about 1100px, centred; reading text up to 70 characters a line.
- **Hit targets:** 34px tall on a desktop, 44px on a phone.

## Components

- **Card:** `--card`, 1px `--line`, radius 10, padding 12px 16px, `--shadow`. A head line (section head), then rows. Rules inside a card are `--rule-soft`.
- **Status dot:** an 8px circle: `--green` working or done, `--amber` waiting on you, `--red` blocked or failed, `--grey` idle or cancelled. Text next to a dot stays `--ink` or `--muted`; only a banner's text takes `--amber-ink`. A pulse only for "in progress", and never under reduced motion.
- **List row:** a status dot or a short status word, the text in `--ink`, an optional second line in `--ink-2` or `--muted`, and a muted time on the right; rows divided by a 1px `--rule-soft` line. On a phone the time drops under the text.
- **Button:** 34px tall, radius 10, 1px `--line`, `--card`, weight 600; hover adds `--shadow`. Primary: `--ink` fill with `--bg` text. Disabled: opacity .4. Destructive: `--red` text, never a red fill unless the step cannot be undone.
- **Banner:** radius 8, padding 8px 12px, `--amber-bg` fill, 1px `--amber` border, `--amber-ink` text. One at a time, at the top.
- **Link:** `--blue`, underlined, in running text and in a list of links; nowhere else.
- **Focus:** `outline: 2px solid var(--amber); outline-offset: 2px` on `:focus-visible`, everywhere.
- **Icons:** 16px line icons in `currentColor`, muted by default. No emoji as icons.
- **Charts:** marks in `--ink` and one state colour; axes and gridlines in `--line`; labels 11–12px, `--muted`. Status colours mean status, never a series.

## Motion

Only to show change: a fade, a slide of a few pixels, a pulse on "in progress". Transform and opacity only, 150–300ms. Under `prefers-reduced-motion: reduce` nothing moves: set animations and transitions to none.

## Phone

The same tokens with the phone sizes above. One column; rows keep a 44px minimum height; page gutters of 16px plus `env(safe-area-inset-*)`. A home-screen web app sets `theme-color` to `--bg` for both schemes.

## Don't

- Don't add an accent colour, a gradient, a purple, or a neon.
- Don't use a status colour for anything that isn't a status.
- Don't use a webfont by default. A brand that needs one says so in its repo's `DESIGN.md`.
- Don't stack heavy shadows. One soft shadow per surface.
- Don't rely on colour alone: a status also has a word or a shape.
- Don't centre a whole page; align to the left edge and the grid.
- Don't hard-code a hex value in a component. Use the variable.
