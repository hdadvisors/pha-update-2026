# TODO.md — punch list

What's left to finish the report. Start every session here. See [LOG.md](LOG.md) for the history behind any line and [METHODOLOGY.md](METHODOLOGY.md) for the data/scope rules that bound the work.

## Data scripts still missing

- [x] `r/acs_stock.R` — housing stock (B25001, B25002/04, B25024, B25034-36, B25041/42): units, occupancy/vacancy, structure type, year built, bedrooms.
- [x] `r/fmr.R` — HUD FY2026 FMR and SAFMR by locality/zip. Files already staged under `data/raw/`.
- [x] `r/oews.R` — OEWS wage affordability, Richmond MSA, latest (2024) release.
- [x] `r/chas.R` extended — Tables 8, 18C, and 17B added for a fact-sheet renter-shortage/cost-burden infographic (`data/chas_gap.rds`); existing Table 7 output renamed `data/chas_cb.rds`. Ran clean 2026-09-04 after correcting three validation tolerances for CHAS's nearest-5 cell rounding (see LOG.md). The infographic/chart itself is not built yet — this is data only.
- [ ] `r/pums/*` — the PUMS engine. `gaps.qmd` sections 1-2 are now unblocked; `pums_labels.R` and `rva_puma.R` are what remain.
  - [x] `pums_collect.R` — ACS 2020-2024 5-year PUMS pull, VA statewide filtered to `puma_region`. Ran clean 2026-09-09 after fixing the real `return_vacant`/`VACS`-duplicate crash (see LOG.md; the two prior entries' diagnosis was wrong). `data/pums_raw.rds` (52,150 rows) and `data/pums_wgt.rds` written.
  - [x] `pums_prep.R` amendment — vacant-for-rent units (`VACS == "1"`, 231 records) now survive into `pums_hh.rds` as a second `record_type` carrying `asking_rent`; group-quarters persons are still dropped. Ran clean 2026-09-09; occupied-household count and the ACS B25003 benchmark are unchanged. `pums_ami.R` gained an occupied-only filter and was re-run (see LOG.md).
  - [x] `pums_ami.R` — six-band AMI banding on HUD FY2026 limits, plus band cross-tabs.
  - [x] `pums_gap.R` — AMI-banded affordable-and-available rental gap and renter-competition table. Ran clean 2026-09-09. `data/pums_gap.rds` (220 rows, geography x basis x band x measure) and `data/pums_gap_occupancy.rds` (60 rows). Regional shortage 23,904 units at or below 30% AMI, 23,991 at or below 50%. Six method decisions settled with Jonathan and recorded in METHODOLOGY.md. **Read the log entry before plotting the 80%+ AMI figures** — the fixed 3-person rent threshold makes 83% of the rental stock affordable at 80% AMI, so the 80/100/120% shortages are near zero or negative and are not comparable to the 2022 baseline's 38,778.
  - [ ] `pums_labels.R` — variable-label lookup from the PUMS data dictionary.
  - [ ] `rva_puma.R` — PUMA map and coverage validation against `_common.R`.
- [ ] `data-notes.qmd` — four PUMS caveats: the mutually exclusive PUMS race groups against the overlapping ACS ones, 2024-dollar incomes banded against FY2026 HUD limits (both from the 2026-08-31 session), and from `pums_gap.R` — the fixed 3-person rent threshold and the contract-vs-gross-rent mismatch on the vacant side.
- [ ] Consolidated rental assistance (LIHTC piece) — blocked on Jonathan sourcing a LIHTC database file. `r/psh.R` already covers the voucher/public-housing program-mix half.

## MLS pipeline — needs a live run

- [ ] `renv::install("tidygeocoder"); renv::snapshot()`
- [ ] Review `data-out/mls_manual_review.csv` (237 unresolved cross-MLS pairs)
- [ ] Run `Rscript r/mls_geocode.R`
- [ ] Once geocoded, `ownership.qmd`'s "Sales inventory and months of supply" callout still needs an active-listings source — the closed-sales MLS export doesn't carry it.

## Chapter gaps

- [ ] `gaps.qmd` sections 1-2 — data is ready (`data/pums_gap.rds`, `data/pums_gap_occupancy.rds`). Chapter build not started.
- [ ] `ownership.qmd` — "Sales inventory and months of supply" callout, depends on an active-listings source.
- [ ] `rental.qmd` — "Submarket rents and vacancy" callout, needs CoStar submarket-level detail.
- [ ] `burden.qmd` — "Cost burden by race and ethnicity (CHAS Table 9)" callout, not yet built.
- [ ] `r/affordcalc.R`'s ownership assumptions (10% down, 30-year term, 1.0% property tax, \$1,500/year insurance, no PMI) are explicit placeholders — need PHA review before treating as final.

## Not started

- [ ] 9 local summaries (`local-*.qmd`) — currently 28-line stubs.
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
