# TODO.md — punch list

What's left to finish the report. Start every session here. See [LOG.md](LOG.md) for the history behind any line and [METHODOLOGY.md](METHODOLOGY.md) for the data/scope rules that bound the work.

## Data scripts still missing

- [x] `r/acs_stock.R` — housing stock (B25001, B25002/04, B25024, B25034-36, B25041/42): units, occupancy/vacancy, structure type, year built, bedrooms.
- [x] `r/fmr.R` — HUD FY2026 FMR and SAFMR by locality/zip. Files already staged under `data/raw/`.
- [x] `r/oews.R` — OEWS wage affordability, Richmond MSA, May 2025 release (file `MSA_M2025_dl.xlsx`).
- [x] `r/chas.R` extended — Tables 8, 18C, and 17B added for a fact-sheet renter-shortage/cost-burden infographic (`data/chas_gap.rds`); existing Table 7 output renamed `data/chas_cb.rds`. Ran clean 2026-09-04 after correcting three validation tolerances for CHAS's nearest-5 cell rounding (see LOG.md). The infographic/chart itself is not built yet — this is data only.
- [x] `r/chas.R` extended again (2026-09-10) — Tables 18A, 18B, and 17A added, plus Table 8's owner rows, for `fact-sheet-chas.csv`: combined-tenure, 50%-AMI gap and cost-burden figures, one row per locality, for the 6 non-PUMS-coverage localities (Hanover, Goochland, Powhatan, New Kent, Charles City, Ashland). Reproduces the methodology behind the New Kent print fact sheet — ran clean, New Kent's row matches the artifact exactly. See LOG.md for the negative-`needed_not_built` surprise in 5 of the 6 localities and the resulting fact-sheet framing guidance (lead with `gap_total`, not `needed_not_built`).
- [ ] `r/pums/*` — the PUMS engine. `gaps.qmd` sections 1-2 are now unblocked; `pums_labels.R` and `rva_puma.R` are what remain.
  - [x] `pums_collect.R` — ACS 2020-2024 5-year PUMS pull, VA statewide filtered to `puma_region`. Ran clean 2026-09-09 after fixing the real `return_vacant`/`VACS`-duplicate crash (see LOG.md; the two prior entries' diagnosis was wrong). Re-pulled later the same day with `BDSP` added to the vacant supplement and `RNTP` added to the main call — 49 variables, 48 in the main call, identical 52,150 rows. `data/pums_raw.rds` and `data/pums_wgt.rds` written.
  - [x] `pums_prep.R` amendment (see also the utility-allowance line below) — vacant-for-rent units (`VACS == "1"`, 231 records) now survive into `pums_hh.rds` as a second `record_type` carrying `asking_rent`; group-quarters persons are still dropped. Ran clean 2026-09-09; occupied-household count and the ACS B25003 benchmark are unchanged. `pums_ami.R` gained an occupied-only filter and was re-run (see LOG.md). Amended again 2026-09-09 to carry `bedrooms` on both record types and `contract_rent` on occupied cash renters; every prior figure is unchanged.
  - [x] `pums_ami.R` — six-band AMI banding on HUD FY2026 limits, plus band cross-tabs. Amended 2026-09-09 to add a within-band cost-burden count/share (`cb_estimate_*`, `cb_burdened_share`, `cb_severely_share`) to `pums_ami_bands`, sourced from `pums_hh.rds`'s existing `cb_label`. Households with no cost-burden classification (zero/negative income, no-cash-rent renters) are folded into Not cost-burdened, per Jonathan's call. Ran clean 2026-09-09; 48-row `pums_ami_bands` output and the ACS B25003 benchmark are unchanged.
  - [x] `pums_gap.R` — AMI-banded affordable-and-available rental gap and renter-competition table. Ran clean 2026-09-09, then twice more the same day: once for the bedroom-based rent ceiling and the contract-to-contract rent measure, then once for the gross-rent-on-both-sides measure that ships. `data/pums_gap.rds` (220 rows, geography x basis x band x measure) and `data/pums_gap_occupancy.rds` (60 rows). Regional shortage 23,788 units at or below 30% AMI, 26,520 at or below 50%. Method decision 1 revised once and decision 2 twice; all six recorded in METHODOLOGY.md. **The 80%+ AMI figures are still not plottable** — no threshold-basis or rent-measure change moves them, because the 80% AMI ceiling sits above nearly the whole Richmond rental stock. See the log entry.
  - [ ] `pums_labels.R` — variable-label lookup from the PUMS data dictionary.
  - [ ] `rva_puma.R` — PUMA map and coverage validation against `_common.R`.
  - [x] Utility allowance — settled 2026-09-09. The differential is added to the 231 vacant asking rents rather than subtracted from the ceilings, so the ceilings and every occupied record's real `GRNTP` stay as they are. `pums_prep.R` section 7a builds `asking_rent_gross` from a survey-weighted median gross-minus-contract differential by bedroom count ($82/$96/$156/$237/$324/$330 for 0 to 5-or-more bedrooms), and `pums_gap.R` prices both sides on gross rent. Regional shortage 23,788 at or below 30% AMI, 26,520 at or below 50%. Details in METHODOLOGY.md and the 2026-09-09 log entry.
- [ ] `data-notes.qmd` — four PUMS caveats: the mutually exclusive PUMS race groups against the overlapping ACS ones, 2024-dollar incomes banded against FY2026 HUD limits (both from the 2026-08-31 session), and from `pums_gap.R` — the bedroom-based generic household size behind the rent ceilings, and the imputed gross rent on the vacant side, which adds a bedroom-level utility differential to the asking rent.
- [x] Consolidated rental assistance (LIHTC piece) — landed 2026-12-17. `r/lihtc.R` (Virginia Housing awards via the HFV preservation dashboard, Sept 2025 vintage) and `r/assisted_universe.R` (VH LIHTC plus NHPD for other programs, five program groups). `rental.qmd` now shows LIHTC vs other programs (`fig-program-mix`, `fig-nhpd-risk`). `r/psh.R` still covers the voucher/public-housing program-mix half.
  - [ ] Eyeball the match review printout at the end of `Rscript r/assisted_universe.R`: the four zero-name-overlap pass-1 matches (Ivy Walk I, Maury Park, Dunston Manor, Imani Mews) and the 12 NHPD "LIHTC" properties with no VH match (2,738 units).
  - [ ] Decide whether to add the 43 listing-only awards (4,257 units, mostly 2020-2025) once Virginia Housing issues compliance periods. Today they appear only in the callout.

## MLS pipeline — needs a live run

- [ ] `renv::install("tidygeocoder"); renv::snapshot()`
- [ ] Review `data-out/mls_manual_review.csv` (237 unresolved cross-MLS pairs)
- [ ] Run `Rscript r/mls_geocode.R`
- [ ] Once geocoded, `ownership.qmd`'s "Sales inventory and months of supply" callout still needs an active-listings source — the closed-sales MLS export doesn't carry it.

## Chapter gaps

- [x] `gaps.qmd` sections 1-2 — built 2026-12-09 on the fact-sheet decomposition (`r/pums/pums_gap_sheet.R` → `data/pums_gap_sheet.rds`; matches all 24 printed components for Richmond, Henrico, Chesterfield). Rendered and checked with `quarto render gaps.qmd`. Rebuilt 2026-12-17 as one section around a flow chart. The two homeownership sections still carry the old kbl/preliminary draft.
- [x] (Tested 2026-12-17: holds within about 2% for the three-locality total; see METHODOLOGY.md.) Confirm the fact sheets' residual-identity assumption (every not-burdened renter at or below 50% AMI sits inside the available set) before reusing the wording for other localities — see LOG.md 2026-12-09.
- [ ] `ownership.qmd` — "Sales inventory and months of supply" callout, depends on an active-listings source.
- [x] `rental.qmd` — submarket asking-rent figures built 2026-12-14 (`r/costar_submarkets.R` → `data/costar_submarkets.rds`): rent levels by locality panel (figure), and change since 2022 Q2 (table, `tbl-submarket-growth`, rows colored by parent locality). Not yet rendered in the book.
- [ ] CLAUDE.md says `costar_*`/`mls_*` exports stay private per `.gitignore`, but `.gitignore` now commits all of `data/` and `data-out/` (commit a9b4bb5). The repo is public, so `data-out/costar_*.csv` would publish CoStar data on push. Decide before pushing: restore the ignore rule or accept the exposure.
- [x] `demand.qmd` revised 2026-12-15: population trend now covers the full 8-locality region with a core-vs-outer percent-change figure (`fig-pop-growth`); the age pyramid is replaced by a 55-64 / 65-74 / 75+ trend at ACS 2014, 2019, and 2024 (`r/acs_age.R` -> `data/acs_age.rds`). Components, projections, and the Since 2022 callout stay on the core four. Rendered; needs a read-through.
- [x] `burden.qmd` — finished 2026-12-09: NA period labels fixed, CHAS Table 9 race section (`r/chas_race.R`), OEWS rent-by-wage section, typed numbers moved to inline R, closing summary. No "Since 2022" callout on the locality, AMI, race, or wage sections (no comparable 2022 baseline). Mortgage delinquency dropped as out of scope.
- [ ] `r/affordcalc.R`'s ownership assumptions (10% down, 30-year term, 1.0% property tax, \$1,500/year insurance, no PMI) are explicit placeholders — need PHA review before treating as final.

## PHA review (Hypothesis, 2026-12-09/10) — still open

Label, wording, and caveat fixes landed 2026-12-15 (see LOG.md). What remains needs a decision or new content:

- [x] Ownership: income needed to buy by locality and for the core localities, annual 2020-2025 (`r/own_income_needed.R`, last section of `ownership.qmd`). Landed 2026-12-17.
- [ ] Ownership: sentence on property-tax and wealth effects of home values; confirm which localities the MLS "regional median sale price" covers (PHA summary file) and say so in the text.
- [ ] Early-2027 MLS refresh: rerun `r/mls_stats.R` then `r/own_income_needed.R` to add complete-year 2026 to the income-to-buy figure (it appears automatically; update the chart axis note, "Since 2022" callout, and `mls_cap`/alt text if figures change). Decide whether local summaries move from June 2026 to annual 2026.
- [ ] Rental: assisted units by locality graphic (`data/assisted_universe.rds` now carries `geoid` and `program_group`, so this is a plot away). The LIHTC affordability-lapse sentence is resolved: the end-date caveat now sits in the "About the LIHTC data" callout.
- [x] Gaps: Table 4.1 as a fact-sheet-style graphic. Landed 2026-12-17 as `fig-gap-flow`, with `fig-gap-locality`; the full-figures table was removed the same day.
- [ ] Gaps: reconcile `r/affordcalc.R` assumptions with the PHA analyst's (FRED annual-average rate, 0.95% tax, \$1,445 insurance per \$300k, 10% down, 28% of income); the italic note under `fig-starter-gap` is gone (replaced by in-plot group captions, 2026-12-17).
- [ ] Burden: explain why FMR rather than CoStar rent in the wage chart; add a Summary callout to every regional chapter.
- [ ] Local Richmond: say whether the assisted-unit count includes LIHTC; add 2-year asking-rent change to Table 14.3.

## Not started

- [x] `local-richmond.qmd` — first full draft on the shared `_local-template.qmd` (2026-12-09). Data: `r/acs_local_extra.R`, `r/local_summary.R`, `acs_stock.rds` re-run. Rendered with `quarto render local-richmond.qmd`; numbers checked against the PDF and the mock-up.
- [ ] 7 more local summaries (Chesterfield, Henrico, Hanover, New Kent, Charles City, Goochland, Powhatan) — convert each stub to the YAML-flags-plus-include shape (the CHAS, ACS-rent, and no-assisted branches already render; they need a polish pass).
- [ ] Ashland local summary — deferred. Needs: `r/acs_local_extra.R` Ashland place pulls (B25003, B25070, B25091, B25077, B25064), an Ashland MLS series in `r/mls_stats.R`, an Ashland row in `local_summary.R`, and the no-BPS supply chart (B25034 units built 2020 or later). Ashland's third PDF takeaway is no longer true after the burden correction; Jonathan rewrites it.
- [ ] Reliability treatment on secondary-locality pages: the template suppresses renter income when its CV exceeds 30, but `local_summary.rds` does not carry CVs for burden, rent, or income. Add before building the four secondary pages.
- [ ] Retire `r/local_stats.R`, `data/local_stats.rds`, and `local_summary_stats_scratch.csv` once all nine pages are built.
- [ ] Check for duplicate figure/table labels across the nine local pages on the first full `quarto render`.
- [ ] Canva fixes: Richmond renter cost burden 52% (not 50%), New Kent renter burden 39% (not 36%) and income to rent $68,840 (not $69,100), Ashland burden 22% owners / 48% renters (not 34% / 55%) and its third takeaway. Also review three PDF roundings: Hanover renter burden 44.5% (prints 45%), Hanover rent growth 39.5% (prints 39%), New Kent rent growth 61.4% (prints 62%).
- [ ] `tracker.qmd` — regional progress tracker.
- [ ] `exec-sum.qmd` — executive summary, derived from `archive/soh-2026/`.

## Final assembly

- [ ] `data-notes.qmd` sweep — trim to what's relevant for public/PHA consumption; move technical/internal notes to `METHODOLOGY.md`.
- [ ] Decide whether the repo gets a LICENSE file before final publish.
- [ ] Full `quarto render` completes with no errors, every page written to `docs/`.
- [ ] PDF output renders and lands in `docs/`.
- [ ] Remove the `noindex` robots meta tag from `_quarto.yml`.
- [ ] `grep -rln "@fig-\|@tbl-\|@sec-" *.qmd` shows no match inside a `labs(caption=)` or a `footnote()` call.
- [ ] Every `#| label: fig-` chunk has a matching `#| fig-alt:` line.
- [ ] `git ls-files data-out/` lists no file matching `mls_*` or `costar_*`.
- [ ] Every headline number in the rendered book traces to a `data/*.rds` file — a final number sweep.
- [ ] README.md status line names the report as final rather than in progress.
