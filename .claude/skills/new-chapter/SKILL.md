---
name: new-chapter
description: >
  Scaffold a new Quarto section/chapter .qmd following an HDA Quarto book's chapter
  anatomy (title + setup chunk reading .rds → takeaway-sentence H2s → alternating
  figure/table + narrative paragraphs → per-section change callout → closing summary). Use
  whenever creating a new report chapter or section in an HDA housing report
  (pha-update-2026, fhfh, or similar Quarto book). Trigger on "new chapter", "scaffold
  <section>.qmd", "start the demand/ownership/rental/gaps/burden section".
---

# new-chapter

Scaffold a new chapter `.qmd` that matches the target project's chapter anatomy, theming,
and narrative rules. This skill is **project-agnostic**: it carries the shared HDA chapter
structure but reads the *specific* project's palette, theme, geographies, caption helpers,
and narrative convention from that project's own docs at invocation. Nothing
project-specific is hardcoded here — that keeps the skill portable across HDA reports.

**Chapters consume data only.** They `read_rds()` from `data/`; they never call APIs.
If the data a section needs isn't in `data/` yet, that's a data-script task first
(`/new-data-script`), not a chapter task.

## How to use this skill

1. **Populate the project-config block** (below) from the project's docs.
2. **Emit the chapter skeleton**, substituting config values, adapted to the section the
   user named (its data sources, its takeaway themes from the section plan).
3. **Write it to `<section>.qmd`** and remind the user of the narrative + render workflow.

`references/conventions.md` digests the chart/table + narrative rules. Read it for the full
idiom when needed.

> **Do not scaffold from `references/exemplar-chapter.qmd`.** It is a donor chapter from
> another project in another brand and is **not compliant with any HDA R standard**: twelve
> `theme_hda()` calls where this project uses `theme_pha()`, an `hda_pal` object that exists
> neither in this repo nor in hdatools at any version, hand-written ggtext spans where
> `pha_span()` exists, and hand-built focus palettes where `pha_focus_pal()` exists. Copying
> it errors out on the first chart. Use the **Step 2 skeleton below** as the copy source; read
> the exemplar only to see the anatomy filled in at full length. It is replaced once this
> project has its own compliant chapter. Full detail in that file's own header banner and in
> `.claude/r-standards-audit.md` (finding 4).

## Step 1 — Populate the project-config block

Read the target project's `CLAUDE.md` (chapter anatomy + narrative rule), `METHODOLOGY.md`
(or equivalent internal conventions file, for scope and geography rules), and `_common.R`
(theme, palette, caption helpers, `flag_reliability()`), and fill:

```
### PROJECT CONFIG (fill from CLAUDE.md / METHODOLOGY.md / _common.R before scaffolding)
Setup source        : <e.g. source("_common.R")>
Theme + palette      : <e.g. theme_pha() + pha_pal (6 hexes) ; add_zero_line()>
Palette anchors      : <named hexes for ggtext subtitle spans, e.g. pha_pal[1] green, [6] dark blue>
Geography constants  : <rr/pha/secondary/ashland/virginia + PUMS sets, from _common.R>
Caption helpers      : <acs_cap/pums_cap/chas_cap/... from _common.R — use these, not literals.
                        Derived/assembled data (e.g. gaps) has no single helper: cite the
                        underlying sources' helpers (e.g. pums_cap() + ami_cap())>
Reliability treatment: <flag_reliability(cv 0-100) on secondary-locality + Ashland; suppress
                        Low (CV>30), footnote Medium>
Change-callout        : <this project's per-section callout — e.g. pha "Since 2022" callout-note
                        comparing to baseline_2022; fhfh used an interview-crosswalk callout>
Baseline frame        : <e.g. read_rds("data/baseline_2022.rds") ; delta computed inline>
Table style           : <kbl() |> kable_styling(c("condensed","striped")) ; formattable comma/percent>
Cross-ref rule        : <NO @fig/@tbl/@sec inside labs(caption=) or kbl footnote() — gridtext
                        <a>-tag error; keep cross-refs in the narrative text only>
fig-alt               : <every figure gets #| fig-alt: (posit-dev alt-text skill)>
Section plan          : <the section's scope + takeaway themes from the PLAN's section-content
                        plan and the current phase file>
Section data sources  : <which data/*.rds this section reads>
Commit style          : <type(scope): subject — content(task-N) for a new chapter>
```

If a field isn't in the docs, ask rather than guess.

## Step 2 — Emit the chapter skeleton

Substitute config values. Build takeaway H2s from the section's themes (not data-topic
headings). Alternate figure/table blocks with narrative paragraphs. Canonical anatomy:

````markdown
# <Section title> {#sec-<slug>}

<!-- Purpose: <1-line section purpose>. Narrative rule: takeaway titles + short narrative
     paragraphs (live numbers via inline R) + callouts. -->

```{r}
#| label: setup
#| include: false
source("_common.R")

<obj>      <- read_rds("data/<source>.rds")     # one read_rds() per data source
baseline   <- read_rds("data/baseline_2022.rds") # change-callout baseline (if used)

# Palette anchors — match ggtext subtitle spans to fills
green <- pha_pal[1]; dblue <- pha_pal[6]   # (names/indices from config)

# Inline-scalar block — expose the numbers the narrative cites via `r ...`
<scalar> <- <obj> |> filter(...) |> pull(estimate)
```

## <Takeaway-sentence H2 — a finding, not a topic>

```{r}
#| label: fig-<slug>
#| fig-cap: "<takeaway sentence — the chart's point>"
#| fig-alt: "<full sentence(s) describing the chart's content and trend for screen readers>"

<df> <- <obj> |> <shape the data>

ggplot(<df>, aes(<...>)) +
  geom_<...>() +
  scale_*_continuous(labels = label_dollar()/label_percent()) +
  labs(
    title = "<takeaway sentence — matches fig-cap>",
    subtitle = "<geography / units / years ; ggtext color spans for 2-3 series>",
    caption = <acs_cap("BXXXXX")>,          # caption helper — NEVER a raw @fig/@sec ref
    x = NULL, y = NULL
  ) +
  theme_pha() +
  add_zero_line("y")
```

<One to three short paragraphs under the figure. Open with the finding, stated plainly and
traceable to the figure above. Live numbers come from inline scalars via
`r label_percent()(<scalar>)`, never typed values. State only what the data show. Voice:
`hda-core:hda-style` report-narrative (no contractions, no first person).>

```{r}
#| label: tbl-<slug>
#| tbl-cap: "<table caption>"

<tbl> <- <obj> |> transmute(<clean display columns>)

<tbl> |>
  kbl(align = "<...>") |>
  kable_styling(c("condensed", "striped"), full_width = FALSE) |>
  footnote(general = <caption helper text>, general_title = "", footnote_as_chunk = TRUE)
```

<A short paragraph for the table block.>

::: {.callout-note}
## Since 2022
<Plain-language statement of the change vs the baseline frame, computed inline from
`baseline`. Flag vintage-shifted comparisons. This is the signature per-section callout.>
:::

## <Next takeaway H2 …>

<!-- repeat figure/table + narrative blocks; apply reliability treatment to
     secondary-locality/Ashland figures (suppress CV>30, footnote Medium). -->

::: {.callout-note}
## <Closing summary or data caveat>
<Section wrap-up or a data-universe caveat, as the section needs.>
:::
````

## Step 3 — Remind of the workflow

State these back to the user:

- **Narrative rule:** takeaway H2s + one to three short narrative paragraphs per figure or
  table + callouts. Numbers come from inline scalars; claims stay within what the figure
  shows (no causal explanations the data cannot support).
- **Change callout placement:** add the "Since 2022" box to sections that have a comparable
  baseline metric in the frame — not every H2. Sections with no clean 2022 analogue (e.g.
  DOM, inventory) skip it. Confirm the baseline frame's actual columns once `baseline.R` has
  been built (it's keyed metric × geography); until then the setup-chunk selectors are stubs.
- **Reliability:** secondary-locality + Ashland figures always carry `flag_reliability()`
  treatment (suppress CV>30, footnote Medium).
- **Every figure** gets `#| fig-alt:`. **No `@fig`/`@tbl`/`@sec` cross-refs inside
  `labs(caption=)` or kbl `footnote()`** — gridtext throws an `<a>`-tag error; keep
  cross-refs in the narrative text.
- **ggplot2 4.0 (S7):** override strip text with `strip.text = ggtext::element_markdown()`,
  never a raw `element_text()` — `theme_pha`'s strip element is a ggtext markdown element and
  ggplot2 4.0 only merges elements of the same class. Facet freely; match the class.
- **Render:** prepend the R bin path, then `quarto render <section>.qmd` (one section) or
  `quarto render` (whole book) from project root. Full renders > ~2 min are Jonathan's.
- **Commit** per the project's style guide (e.g. `content(task-N): <subject>`).

## Portability note

This skill lives in-repo (`.claude/skills/`) while it proves out. The project-config-block
design lets the same SKILL.md serve fhfh, pha-update-2026, and future HDA reports — the
change-callout field alone flexes between projects (pha's "Since 2022" vs fhfh's interview
crosswalk). Elevating to user-level (`~/.claude/skills/`) needs no rewrite here.
