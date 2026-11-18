# Session prompt: local summary data assembly + City of Richmond page

**Model:** Opus (chapter build + gap methodology). **Repo:** `R:\hda\pha-update-2026`.

---

You are building the first fully developed local summary page for the PHA 2026 Data Update Quarto book. This session has two parts with a **hard checkpoint between them**:

- **Part 1:** assemble and validate every locality-level number for all 9 localities.
- **Part 2:** build `local-richmond.qmd`, plus the shared template it uses, and render it.

Stop after Part 1 and show me the validation results. Do not start Part 2 until I confirm. The other 8 local pages come in later sessions; this session sets up the data and template they will reuse.

Follow the CLAUDE.md start-of-session checklist first (CLAUDE.md → TODO.md → top of LOG.md → the relevant METHODOLOGY.md sections → `_common.R`). Use `/new-data-script` before writing any new `r/*.R` script.

## Background and decisions already made

- **The PDF is the source of truth.** `pdf/2026_pha_local_summaries.pdf` holds the final print fact sheets (made in Canva, 9 pages: Richmond, Chesterfield, Henrico, Hanover, New Kent, Charles City, Goochland, Powhatan, Ashland). Its numbers are the official locality figures. The current `local-*.qmd` stubs and `data/local_stats.rds` are stale; ignore them as a data source.
- **Except for 3 Canva typos, where the computed values win:**
  - Richmond renter cost burden: **52%** (PDF says 50%)
  - New Kent renter cost burden: **39%** (PDF says 36%). New Kent income needed to afford rent: **$68,840** ($1,721 × 40; PDF says $69,100).
  - Ashland cost burden: **22% owners / 48% renters** (PDF says 34% / 55%). This means Ashland's third PDF takeaway, "highest overall share… cost-burdened" in the region, is no longer true. Flag it; I'll rewrite it.
- **Source CSVs I used for the PDF:**
  - `data-out/fact-sheet-chas.csv`: CHAS gap for the 6 non-PUMS localities.
  - `local_summary_stats_scratch.csv` (repo root): households 2019/2024, permits 2020–25, and burden 2024. No `r/` script produces it, so it must be reproduced by the pipeline.
- **The approved template** is a published HTML mock-up: https://claude.ai/artifact/FQLEYoyDYfBy4AynyfS95H. Read it with the Artifact tool (`action: "read"`). It is built with real Richmond data, and its yellow "template notes" give the data source and variant logic for each block. Treat its numbers as a target to reproduce, not as hardcoded values.
- **Decisions:**
  - Benchmark every locality against **the region only**: the 8 `rr` localities. Sum counts; for medians, use MLS "Richmond Region" and CoStar "Richmond region". Never sum county medians. There is no Virginia column.
  - Section order follows the PDF.
  - **No "Since 2022" callouts** on local pages.
  - **Use gt for every table** on local pages (no kbl).
  - The **assisted housing section** renders only for Richmond, Chesterfield, Henrico and Hanover. Omit it for Charles City, Goochland, New Kent, Powhatan and Ashland.
  - **Gap framing when "needed but not built" is negative** (Charles City, Powhatan, Ashland): mirror the PDF. Drop that component, and show "occupied by higher-income" as need − already-affordable, so it equals the gap. Add one footnote explaining the netting.
  - **Ashland's "new homes since 2020"** comes from ACS year built (B25034, units built 2020 or later), not BPS, because BPS has no town-level data.

## PDF headline numbers (validation targets, typos corrected)

Price is the June 2026 single-month MLS median; its change runs June 2020 → June 2026. Rent is CoStar average asking rent, Q2 2026 (change Q2 2020 → Q2 2026), for the 4 primary localities. For the other 5 it is ACS median gross rent, 2024 (change 2020 → 2024, using annual 5-year vintages). Permits cover 2020–2025. Burden is ACS 2020–2024.

| Locality | Price | Δ | Rent | Δ | HH added | SF permits | MF permits | Owner / renter burden | Income to rent | Income to buy |
|---|---|---|---|---|---|---|---|---|---|---|
| Richmond | $460,000 | +70% | $1,478 | +21% | 14,020 | 2,388 | 9,855 | 26% / **52%** | $59,120 | $134,500 |
| Chesterfield | $440,000 | +54% | $1,708 | +31% | 15,184 | 11,104 | 6,771 | 20% / 52% | $68,320 | $128,900 |
| Henrico | $418,900 | +52% | $1,616 | +29% | 8,901 | 4,714 | 8,670 | 19% / 52% | $64,640 | $122,900 |
| Hanover | $485,000 | +50% | $1,610 | +39% | 3,701 | 3,156 | 326 | 16% / 45% | $64,400 | $141,440 |
| New Kent | $520,000 | +58% | $1,721 (ACS) | +62% | 1,302 | 2,182 | 39 | 17% / **39%** | **$68,840** | $151,260 |
| Charles City | $320,000 | +45% | $1,099 (ACS) | +31% | 15 | 140 | 0 | 20% / 44% | $43,960 | $95,142 |
| Goochland | $697,500 | +80% | $1,614 (ACS) | +43% | 1,836 | 1,883 | 0 | 17% / 34% | $64,560 | $201,100 |
| Powhatan | $635,000 | +98% | $1,168 (ACS) | +4% | 1,060 | 1,013 | 12 | 17% / 44% | $46,720 | $183,524 |
| Ashland | $420,000 | +42% | $1,229 (ACS) | +19% | 11 | 100+ (ACS yr built) | 0 | **22% / 48%** | $49,160 | $123,200 |

**Gap, PUMS (renters ≤50% AMI).** Supply components sum to need; the two outcome components sum to the "occupied by <50% AMI" figure; gap = burdened(mismatch) + burdened(shortage):

| Locality | Need | Occupied by <50% AMI | Higher-income occupied | Not built | Pay affordable | Burdened: mismatch | Burdened: shortage | Gap | Ratio |
|---|---|---|---|---|---|---|---|---|---|
| Richmond | 25,091 | 14,928 | 6,634 | 3,529 | 4,881 | 10,047 | 10,163 | 20,210 | 4 in 5 |
| Chesterfield | 11,003 | 4,510 | 3,859 | 2,634 | 1,270 | 3,240 | 6,493 | 9,733 | 8 in 9 |
| Henrico | 17,715 | 7,851 | 4,565 | 5,299 | 2,469 | 5,382 | 9,864 | 15,246 | 6 in 7 |

**Gap, CHAS (owners + renters ≤50% AMI), as displayed in the PDF:**

| Locality | Need | Already affordable | Higher-income occupied (shown) | Not built | Gap | Ratio |
|---|---|---|---|---|---|---|
| Hanover | 6,725 | 2,360 | 2,950 | 1,415 | 4,365 | 3 in 5 |
| New Kent | 1,435 | 409 | 500 | 526 | 1,026 | 2 in 3 |
| Goochland | 1,615 | 684 | 801 | 130 | 931 | over half |
| Charles City | 810 | 589 | 221 (netted) | — | 221 | over half |
| Powhatan | 1,520 | 734 | 786 (netted) | — | 786 | 3 in 5 |
| Ashland | 1,014 | 638 | 376 (netted) | — | 376 | over half |

The PDF's 3 key takeaways per locality also go into the data, verbatim. Transcribe them from the PDF pages.

## Part 1: data work

Known state of the data (verified last session):

- Locality series that already exist:
  - `mls_stats.rds`: 8 counties + "Richmond Region", monthly 2020-01 to 2026-06. No Ashland.
  - `costar_rental.rds`: all 8 counties + region, quarterly.
  - `bps.rds`: 8 counties, 2000–2025.
  - `acs_tenure`, `acs_value_rent` and `acs_burden`: 8 counties, years 2014/2019/2022/2024 only, no Ashland. `acs_burden.R` deliberately excludes Ashland.
  - `acs_income` (B19013): all 9.
  - `acs_demographics`: all 9, 2024.
  - `psh`, `nhpd`.
  - `pums_gap` and `pums_ami_bands`: core-3.
  - `fact_sheet_chas.rds`.
- `data/acs_stock.rds` is **missing locally**, even though `r/acs_stock.R` exists.
- `r/affordcalc.R` provides `income_needed_for_price()` and `income_needed_for_rent()`. Its defaults are 10% down, 28% DTI, 1% tax and $1,500 insurance at the PMMS rate, applied only at region level so far.

Do the following:

1. **Run `r/acs_stock.R`** to produce `acs_stock.rds` (B25024, B25034; all 9 including Ashland). If it runs longer than about 2 minutes, hand it to me.
2. **New script `r/acs_local_extra.R`.** Keep it separate so the scope of existing scripts stays unchanged. It pulls:
   - **B25119** (median household income by tenure) for `rr` + Ashland (place 5103368, sumlev 160), 2024. Add 2019 too, if cheap.
   - **Ashland place-level** B25003 (tenure; 2019 and 2024, for households added), B25070 and B25091 (burden, 2024), and B25077.
   - **B25064 median gross rent, annual 5-year vintages 2020–2024**, for Charles City, Goochland, New Kent, Powhatan and Ashland. These are the PDF's ACS rent trend lines.
   - Apply `flag_reliability()` throughout and use the `.Renviron` fallback.
   - Validation: reproduce the PDF's ACS rents and % changes and Ashland's 22% / 48% burden and 2,798 → 2,809 households. Log the results.
3. **Ashland MLS.** Clip `mls.rds` closed sales to `geo_ashland.rds`, and add an "Ashland" series to `r/mls_stats.R` with the same columns. The PDF shows $420,000 in June 2026 and +42% since June 2020. If a single month is too thin to reproduce that, report what you get rather than forcing it.
4. **New script `r/local_summary.R` → `data/local_summary.rds` + `data-out/local_summary.csv`.** One tidy table that holds every headline number on the local pages, for all 9 localities plus a region row. It replaces `local_summary_stats_scratch.csv`.
   - **Config columns:** `geoid`, `short_name`, `display_name` ("City of Richmond", "Town of Ashland", …), `gap_method` (`pums` | `chas`), `rent_source` (`costar` | `acs`), `show_assisted` (lgl), and `takeaway_1`–`takeaway_3`.
   - **Headline measures:** every column in the two tables above, plus the region benchmarks used in the at-a-glance table.
   - **Income needed:** compute both values through `r/affordcalc.R`. First check whether `income_needed_for_price()` reproduces the PDF's buy incomes. They imply ratios from 0.288 to 0.297 of price, which suggests locality-specific inputs or inconsistent rounding. If they don't reproduce within about $500, **stop and report the formula difference**. Don't silently hardcode the PDF values or overwrite them.
   - **Gap components:** take them from `pums_gap` (Cumulative, "At or below 50% AMI") plus the within-band split from `pums_ami_bands`, and from `fact_sheet_chas`, with the PDF netting applied. Also compute the "X in Y" display fraction, with "over half" where the PDF uses it.
   - **Validation block:** `stopifnot()` on structure: 9 localities + region, no all-NA columns, and supply components summing to need for every locality. Then a printed comparison of every number against the PDF tables above, showing pass/variance. PDF-vs-computed differences are logged, not gated. The only intended differences are the corrected typos; anything else is a finding to report.
5. **Leave `r/local_stats.R` and the 8 other stubs untouched.** They get retired once all 9 pages are built.

**CHECKPOINT:** stop here. Show me the PDF-vs-computed validation table and any open questions, especially the income-to-buy formula and Ashland MLS. Wait for my go-ahead.

## Part 2: Richmond page and shared template

1. **Architecture.**
   - Put the page body in a shared `_local-template.qmd`. Underscore-prefixed files aren't rendered on their own.
   - `local-richmond.qmd` holds only YAML (`title: "City of Richmond"`), a setup chunk that sets `geo <- "51760"` and reads `local_summary.rds` and the other rds files it needs, then `{{< include _local-template.qmd >}}`.
   - Prefer `include` over `knitr::knit_child()` so chunk labels and `@fig-` / `@tbl-` cross-references work normally.
   - Branch on `gap_method`, `rent_source` and `show_assisted` with `#| include: !expr` / `#| eval: !expr` chunk options and `results: asis` text.
   - Build the Richmond path (pums, costar, assisted) fully. Scaffold the other branches (chas gap, acs rent, Ashland's no-BPS supply chart, assisted omitted) so they render without error, but polishing them is for later sessions.
2. **Sections, in order** (follow the artifact for content and chart forms):
   1. One-line intro.
   2. `## Key takeaways`: the first H2, with the 3 PDF bullets. Not a callout.
   3. At a glance: a gt table grouped into Market, Growth since 2020 and Cost burden. Columns are locality | region | vs. region.
      - The vs. region column shows +/− % for prices and incomes, "X% of region" for counts, and ± pts for burden.
      - Color it orange-deep for less affordable than the region, teal for more, and muted grey for neutral.
      - Add `fontawesome::fa()` icons in the label column and small inline HTML bars for the burden shares.
   4. Ownership: an MLS monthly median price line (locality vs. a grey region line) and a gt sales-activity table. Compute days on market from `mls_transactions.rds`, not as a median of monthly medians.
   5. Rental: a CoStar quarterly asking-rent line vs. region and a gt inventory/vacancy table. The ACS branch uses B25064 2020–2024 columns instead and drops the table.
   6. Income vs. cost: horizontal bars for median household income, median renter income (B25119), and income needed to rent and to buy. Then % growth since 2020 for price, rent and income, against region where valid. Note the mismatched periods in the subtitle or caption.
   7. Growth and supply: stacked SF/MF permit columns for 2020–2025 and a gt stock table (units in structure and year built vs. region).
   8. Who lives here: a gt household profile (households, renter share, living alone, family households, households with someone 65+, average household size, under 18, 65+) vs. region. The region's average household size is a household-weighted mean of B25010.
   9. Cost burden: stacked horizontal bars of cost-burdened and severely cost-burdened shares, owners and renters, locality vs. region, using `cb_pal`.
   10. Gap: H2 in the PDF's wording. Show the need as a single horizontal bar split into its components, using ggplot `geom_rect`, with a dashed outline for "not built" and a bracket/label for the gap; no ggpattern or new dependencies. Follow it with a gt table grouped into Total need / Current supply / How it plays out / The gap. Bullets include the share of the core-3 regional shortage.
   11. Assisted housing (when `show_assisted`): gt tables of HUD units by program (`psh`, latest year) and NHPD properties by expiration window.
   12. Closing "About these data" callout, using `@sec-` cross-refs to the regional chapters and a method sentence chosen by `gap_method` / `rent_source`.
3. **Conventions.**
   - Use `theme_pha()` and `add_zero_line()`. Titles are takeaway sentences. Subtitles are ≤50 characters and use ggtext color spans instead of legends. Captions come from the `_common.R` helpers. Every figure gets `#| fig-cap:` and `#| fig-alt:`.
   - Every bullet is traceable to a figure or table and uses inline R, not typed numbers.
   - Write takeaway H2s with inline R where the wording depends on the locality.
   - Follow the narrative rule: no drafted paragraphs.
4. **gt styling.** Add a `gt_pha()` helper to `_common.R`: Noto Sans, `pha_pal` accents, row-group label styling, a thin rule set, tabular numbers, and a source-note footer. Every local-page table uses it.
   - Add `gt` (and `fontawesome` if it isn't already a dependency) to renv with `renv::install()` + `renv::snapshot()`, run from a temp script. Ask me before installing.
   - Avoid gtExtras unless an inline bar can't be done with `text_transform()` + HTML.
5. **Render.** Run `quarto render local-richmond.qmd` (see the README for the PATH prepend). Check the output in the browser pane: figures, gt tables, the TOC with inline-R headings, and that dark-mode text in gt tables stays legible.
   - Cross-check every number on the rendered page against the Richmond rows above and the artifact.
   - Don't run a full book render; I'll do that.

## End of session

- **TODO.md:** check off Richmond and the data items. Add the 8 remaining pages and the retirement of `local_stats.R` / the stubs.
- **LOG.md entry:** what changed, PDF-vs-computed variances, the income-to-buy finding, Ashland MLS results, open items.
- **CLAUDE.md:** amend the chart-and-table conventions so local pages use gt via `gt_pha()`. Add `_local-template.qmd` and the new scripts to the repo map.
- **METHODOLOGY.md:** replace the line saying the Quarto local pages are source material for the Canva sheets. The PDF is now the source, and the pages are the detailed web companion. Document the CHAS netting rule and the rent-source split.
- **README.md** if anything user-facing changed.
- Then commit with `hda-git:commit`. The data commit and the content commit can be separate.
- Also give me the Canva fix list again (the 3 typos plus the Ashland takeaway).
