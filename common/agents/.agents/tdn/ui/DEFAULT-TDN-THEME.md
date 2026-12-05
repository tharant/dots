# TDN Theme — Dark Mode Reference

The colorscheme, typography and dashboard grammar of the shadetree UI ("TDN"),
written so an agent can reproduce it exactly — as a web app or as a TUI — without
reading the source. This is the default look for new projects.

Canonical sources (when the web and this document disagree, they win):
- `shadetree-web-ui/shadetree-ui/src/app/app.css` — every color as a `:root` / `.dark`
  custom-property pair; fonts; focus ring; the statusline chevron geometry.
- `tailwind.config.ts` — role names → tokens, type scale, radii.
- `components/Continuity/StatusLine.vue`, `components/Base/{TimeChart,Sparkline,Lamp,RateValue}.vue`.
- Contrast figures below are measured WCAG 2.x ratios, not aspirations.

## Visual references

The reference captures are kept privately and are not part of this public
repository. Reproduce the look from the tokens and geometry below; compare
against the live deployment when you have access.

For a visual comparison, an agent's output should be checked segment-by-segment
against [the status ribbon](#the-status-ribbon-statusbar) and
[the chart grammar](#dashboard-charts-the-livestatus-grammar): match surfaces
first (`plane` margins, `card` panels, `well` plot), then the two-hue signals —
the fastest visual tell is that **rates are blue/orange, state is green/amber/red,
and everything else is neutral**.


## The core idea: a two-hue signal system

The theme is a warm-neutral world with **one working accent** and **one pair of
direction hues**. There is deliberately no violet, no magenta, and no generic
"blue brand" color. Colors carry meaning, not mood:

- **Spruce/teal accent** — interactive, brand, focus, "this is live and ours".
- **Blue (down) / orange (up)** — traffic and direction, nowhere else.
- **Green / amber / red** — the state ladder: working / idle-warn / failing.
- **Warm neutrals (bone→charcoal)** — surfaces and ink. Nothing chromatic that
  does not carry a signal.

In dark mode the world is a near-black charcoal with a warm paper-white ink;
the accent flips from a dark spruce (light mode: `#0f6b52`) to a light teal
so it keeps its contrast against black.

## Surfaces and ink (the token table)

Tokens are roles, never raw colors: no `#hex` may appear outside `:root`/`.dark`.
In dark mode `well` and `sunk` are **darker** than the plane (recesses), while
`card` is the one raised surface.

| Role | Dark (`.dark`) | Light (`:root`) | What it is |
|---|---|---|---|
| `plane` | `#121210` | `#f4f1ea` | Page background / body |
| `card` | `#1b1b19` | `#fbf9f5` | A raised panel, a status segment |
| `well` | `#0c0c0b` | `#ebe7de` | A recess: inputs, code blocks, **chart plots** |
| `sunk` | `#070706` | `#e3ded2` | Deeper still: pressed wells |
| `hover` | `#232320` | `#ece7dc` | Row/button hover; no alpha games |
| `active` | `#282824` | `#e4ded1` | Row/button active |
| `ink` | `#f6f4ef` | `#1b1a16` | Primary text + **figures** |
| `ink-muted` | `#b0aa9c` | `#5d5749` | Labels, secondary text |
| `ink-faint` | `#8b8577` | `#6a6555` | Icons-in-repose, separators (`·`), units, empty states |
| `line` | `#2e2d29` | `#ded8ca` | Hairline borders, chart grid |
| `line-strong` | `#403e38` | `#c9c1ae` | Emphatic hairline: axis baselines, section rules |
| `accent` | `#3fb8a0` | `#0f6b52` | Spruce: focus ring, links, primary action, live-mark |
| `accent-strong` | `#57cdb4` | `#0b5642` | Accent hover/filled-control text on dark; bright-cyan slot in a TUI |
| `accent-soft` | `#21342f` | `#d3e0d8` | Accent wash background (chips, the anchor segment) |
| `accent-ink` | `#0c0c0b` | `#ffffff` | Text on an accent fill (flips with the theme) |
| `down` | `#3987e5` | `#1f64b8` | Download / receive — blue |
| `up` | `#e0813f` | `#b0480a` | Upload / transmit — orange |
| `lamp-on` | `#3ddc84` | `#067f27` | State lamp: green, handshaked ≤ 10 min |
| `lamp-idle` | `#fab219` | `#955a08` | State lamp: amber, reachable-not-transferring |
| `lamp-off` | `#4a4842` | `#9a9284` | Missing/never: a **hollow ring**, not a dim fill |
| `danger` | `#ef5f5f` | `#bd3129` | Failure |
| `danger-soft` | `#3d2626` | `#ecd6cf` | Danger wash background |
| `scrim` | `rgb(0 0 0 / 0.62)` | `rgb(27 26 22 / 0.38)` | Modal overlay |

Constraints the table carries:
- Tokens are hex-valued CSS custom properties: **opacity modifiers can't apply**
  (`bg-card/50` does nothing). Fills-with-alpha exist only as the `scrim`, the
  lamp's `opacity-20` halo element, and the accent washes (`accent-soft`,
  `danger-soft`). Copy that pattern: want a lighter fill? Add an explicit role
  token, not an alpha.
- Dark mode is a `.dark` class on `<html>` (no `prefers-` media query). The web
  app uses **zero `dark:` utilities** — every color flips via tokens.

## Measured contrast (dark mode)

| Pair | Ratio | Use |
|---|---|---|
| `ink` on `card` / `plane` / `well` | 15.7 / 17.1 / 17.8 | Everything that matters |
| `muted` on `card` | 7.5 | Labels, secondary text |
| `faint` on `card` | 4.7 | Separators, units — decorative tier |
| `accent` on `plane` / `card` | 8.1 / 7.0 | Focus, links, live marks |
| `down` / `up` on `card` | 4.7 / 6.1 | Chart lines, rates |
| `danger` on `card` | 5.3 | Failures |
| `line` on `card` | 1.25 | Borders only — never text |

Light mode pairs (same roles): ink/card 16.6, muted/card 6.8, faint/card 5.5,
accent/card 6.2, down/card 5.6, up/card 5.3, danger/card 5.5.

## Typography

| Run | Face | Size / line | Notes |
|---|---|---|---|
| `label` | sans | 0.6875rem / 1.0rem | Uppercase caption; +0.06em tracking |
| `ui` | sans | 0.8125rem / 1.125rem | The default control size |
| `body` | sans | 0.9375rem / 1.5rem | Prose |
| `title` / `subhead` | sans | 1.125rem / 1.5rem, −0.01em | Page sections / sub-page headers |
| `head` | sans | 1.375rem / 1.75rem, −0.015em | Page `<h1>` |
| `display` | sans | 2.125rem / 2.25rem, −0.02em | The dashboard's hero rate |

- **Sans: Inter** (self-hosted woff2 subsets; variable weight used as `400 600`).
  Fallbacks: `ui-sans-serif, system-ui, -apple-system, 'Segoe UI', Roboto, 'Helvetica Neue', Arial`.
- **Mono: IBM Plex Mono**, weights **400 and 500 only** (`ui-monospace, SFMono-Regular, 'SF Mono', Menlo, Consolas`) — the mono face is the **figures face**: every rate, counter, byte figure, SHA and timestamp is mono; 500 is the emphasis rung. Non-ASCII in a mono slot deliberately falls back to Inter rather than shipping more mono subsets. Prose is sans.
- `font-variant-numeric: tabular-nums` is the body default — a column of rates
  must not jitter as digits change. Set it in TUI terms: figures align, always.
- `-webkit-font-smoothing: antialiased; text-rendering: optimizeLegibility`.
- Anti-pattern encoded in the theme: `display` is the *hero's* size; a sub-page
  header reaching for it would shout louder than the page it sits under — that's
  why `subhead`/`title` exist as separate rungs sharing the same numbers.

## Shape and feel

- **Hairlines, not shadows.** Borders are 1px `line`/`line-strong`; elevation is
  expressed by surface roles (`well` ⊂ `card` above `plane`), never drop-shadows.
- **Two radii:** `control: 4px` (buttons, inputs, chips — a machined edge) and
  `card: 10px` (panels). Nothing larger; pill shapes only for tiny swatches.
- **One focus treatment:** `:focus-visible` → 2px `accent` outline, offset 2px,
  radius inherited. It is the only focus ring in the app.
- **Scrim** `rgb(0 0 0 / 0.62)` behind dialogs in dark mode.
- Density: compact rows (`py-0.5`–`py-2`), icons at `size-3` (12px) with
  `text-faint`, separators as a literal `·` glyph in `text-faint`.
- The only ambient animation is the state lamp's **breathing** halo
  (`continuity-breathe`: 2.4s ease-in-out infinite, scale 0.82, opacity 0.55 at
  the trough) — and it honors `prefers-reduced-motion`.

## The status ribbon (statusbar)

One thin band at the bottom (`border-t border-line px-2 py-1.5`), drawn as a
**powerline ribbon that reads right-to-left**: the anchor (build segment) sits
at the right; each added segment overlaps it leftward. Chevron geometry:

- Notch depth `--pl-notch: 7px`. Each segment is clipped to a polygon with a
  **point out to its left** and a **notch cut into its right**
  (`polygon(7px 0, 100% 0, calc(100%-7px) 50%, 100% 100%, 7px 100%, 0 50%)`).
- Segments overlap by exactly the notch depth so each point fills the previous
  notch — the band reads as one solid ribbon.
- The **rightmost segment drops its right cut** (`--pl-seg-last`), because
  nothing follows to fill its notch. The rightmost slot must therefore be the
  always-visible segment.
- Segment padding: `ps-2.5 pe-[calc(var(--pl-notch)+0.5rem)]`
  (`pe-3` on the rightmost), and `ms-[calc(-1*var(--pl-notch))]` on the overlap.

| # | Segment (left→right in DOM, added outward) | Surface | Shown from | Content |
|---|---|---|---|---|
| 1 | Host | `card` | `xl` (1280) | CPU glyph + load, `·`, memory glyph + used (mono `text-ink`) |
| 2 | Filter/DNS | `well` | `lg` (1024) | QPS unit, `·`, total queries, `·`, % blocked, `·`, DNS clients |
| 3 | VPN | `card` | `xs` (576) | connected/total peers (glyph users), `·`, ↓ rate, ↑ rate |
| 4 | Build (anchor, always) | `accent-soft`, text `accent-strong` | always | code glyph, project, release, `@sha` |

Within every segment: icon `size-3 text-faint` (12px), **figure in
`text-ink` mono**, label word in `text-muted`, `·` separators
`text-faint`, unknown/no-data = a literal `—`. Icons carry meaning and sit
before their number. The whole ribbon is `aria-hidden` with one `sr-only`
sentence equivalent — TUI port: give each segment a name a screen reader
could read as a sentence.

State lamps (9px filament, 3px halo): `on` → green steady/breathing while
transferring; `idle` → amber; `off` → hollow `2px` ring of `lamp-off`
(visibly "never had data", not "currently idle"); `error` → red.

## Dashboard charts (the livestatus grammar)

This section is the grammar of `TimeChart` / `Sparkline` / `RateValue` — the
dashboard's graph language. Port it wholesale.

**TimeChart (trend):** an `svg` stretched with `preserveAspectRatio="none"`, so
every stroke sets `vector-effect="non-scaling-stroke"` and every **label lives
in HTML outside the plot** (SVG text would distort).

- Plot area: the `well` recess; hairlines only — **exactly two horizontal
  rules**: the scale-ceiling rule (`line`, 1px) and the axis baseline
  (`line-strong`, 1px). Intermediate gridlines are refuse; the two series share
  one scale, so the chart answers "where does one line sit against the other".
- Series: `tx` path `stroke: up`, `rx` path `stroke: down`, both 1.5px,
  `linejoin round`, no fill areas. **Receive is painted last** so its line wins
  the crossing.
- Hover: a single 1px vertical cursor in `ink-faint`; the readout row keeps its
  slot whether or not you're hovering (no pixel moves on hover) —
  `↓ <rx> text-down · ↑ <tx> text-up · <time> faint`, all `font-mono text-label`.
- Legend: flush right; swatch is a 16×2px rounded bar (`h-0.5 w-4 rounded-full`)
  in the series color, cap-case word in `text-muted`.
- Scale: "nice" 1/2/5×10ⁿ ceiling, floored at 1 kB/s so silence doesn't
  amplify sampling noise; idle/empty = `text-faint` sentence, not a chart.

**Sparkline (pulse, per-row):** the last 7 ticks as **bars** — 3px wide, 1px
gap, `rounded-[1px]`, container height 1rem (16px). Bars color by direction
(`down`/`up`) against a **page-shared scale passed in** — self-scaling bars
would lie. Height floor 12% so an idle tick is still visibly a tick; a gap in
the record (`null`) is **left padding**, not zero.

**RateValue (mono figure):** an inline `ch`-sized grid (mono, tabular) holding
`arrow + value + unit` so digits change without reflow: arrow glyph in
`text-faint`, value colored **by direction** (`down`/`up`), unit in
`text-faint`/`text-muted`, `—` when unknown. Sizes: `head` (dashboard hero),
`ui`, `compact` (status ribbon).

## TUI mapping

Truecolor first (this palette is not built around ANSI-256; if the terminal
can't do truecolor, degrade by nearest-256 and accept the shift):

| Terminal role | Value | Token |
|---|---|---|
| background | `#121210` | `plane` |
| alt background (panes, sidebars) | `#1b1b19` | `card` |
| selection / active pane bg | `#282824` | `active` |
| recessed bg (prompt line, help) | `#0c0c0b` | `well` |
| foreground (body text) | `#f6f4ef` | `ink` |
| muted text | `#b0aa9c` | `ink-muted` |
| faint text (borders, separators, disabled) | `#8b8577`; hairlines `#2e2d29` | `ink-faint` / `line` |
| accent / focus / interactive | `#3fb8a0` (hover `#57cdb4`) | `accent` |
| accent background (status anchor) | `#21342f` with fg `#f6f4ef`/`#57cdb4` | `accent-soft` |
| direction in | `#3987e5` | `down` |
| direction out | `#e0813f` | `up` |
| state ok / warn / error | `#3ddc84` / `#fab219` / `#ef5f5f` | `lamp-on` / `lamp-idle` / `danger` |

Suggested ANSI-16 slotting (for cterm256/16 fallbacks):

- black `#0c0c0b`, bright-black `#282824`, white `#b0aa9c`, bright-white `#f6f4ef`
- red `#ef5f5f` (bright same), green `#3ddc84`, yellow `#fab219`
- blue `#3987e5`, cyan `#3fb8a0`, **bright-cyan `#57cdb4`**
- magenta: the palette has none by design. If a TUI needs a fifth signal hue
  (e.g. diff-conflict red), reuse `#e0813f` (up) — keep the two-hue discipline
  over inventing violet.

TUI adaptation of the web grammar:

- The **statusline = exactly this theme's status ribbon**: rightmost segment is
  the always-present anchor (build: `accent-soft` bg, `project release @sha`),
  then leftward VPN (peers + ↓/↑ rates), DNS/filter counts, host load/memory,
  each segment `bg: card` (DNS band `well`), powerline **left-pointed wedge**
  separators (the classic right-half glyph, U+E0B0-family — its thin end sits to
  the left, filling the previous segment's notch; a plain terminal can use
  `[`/`|` in `line-strong`), overlap = notch, rightmost drops its right cut.
  Unknown figure is `—`.
- Charts: two hairline rules only (ceiling + baseline), series as 1px-weight
  lines `↑ tx = up-orange`, `↓ rx = down-blue` on `well` bg, mono `text-label`
  legend with 2px-tall color dash, `—` placeholders.
- Figures render as **IBM Plex Mono (regular, 500 for emphasis)** where the
  terminal allows a font (kitty, iTerm2, WezTerm); align numbers by padding to
  fixed width (tabular-nums discipline).
- Lamps: 1 char. `●` in green (steady = reachable; pulse/braille spinner while
  transferring), `●` amber idle, `○` hollow for never-handshaked, `●` red error.
- The `well` recess is your "surface for things the user is *inside*": inputs,
  code, chart panels — same inversion as the web (recess darker than plane in
  dark mode).

## Rules for future web work (the encoded conventions)

- Color only in tokens; a new color = a `:root` + `.dark` pair + a role name.
  A palette change moves every consumer (charts, ribbon, docs prose) at once.
- Figures are `text-ink`, in the mono face, tabular. Labels are `text-muted`.
  `text-faint` is for what's decorative. `—` is the only "unknown".
- No `dark:` utilities, no inline hex, no alpha on tokens. Want translucency?
  Add a role and keep it theme-aware.
- Hairlines 1px on `line`/`line-strong`; elevation by surface role; radii 4/10px.
- Charts: one scale, two rules, labels outside the plot, receive drawn last,
  shared scale across every sparkline on a page.
- The status ribbon's segment order is load-bearing (rightmost = always
  visible = the anchor that drops its right cut).
- Everything live gets either a lamp (state) or a rate (direction) — never both
  colors competing for one meaning.

## Light mode, for completeness

Same roles, paper-warm: plane `#f4f1ea`, card `#fbf9f5`, well `#ebe7de`,
ink `#1b1a16` (16.6 : 1 on card), accent darkens to spruce `#0f6b52` with white
`accent-ink` (6.5 : 1). The theme was built dark-first; keep the dark table
canonical.
