# METHODOLOGY.md — internal data and methodology reference

Internal reference for sessions. Not for public consumption — the PHA-facing methodology (AMI bands, gap definitions, reliability policy, source vintages) lives in `data-notes.qmd`. This file holds the scope and geography calls behind the numbers that don't belong in a public appendix.

## Geography and PUMS

- PUMS regional default is core-3 (Chesterfield, Henrico, Richmond city). Hanover cannot be isolated from the mixed outer PUMAs (08501, 14501), so it never gets a PUMS-based locality estimate — it enters only through county-level ACS tables. Both PUMA sets (`puma_core3`, `puma_region`) are encoded in `_common.R`.
- PUMS locality estimates are core-3 only. Never build one for Hanover or the secondary counties (Charles City, Goochland, New Kent, Powhatan).
- Ashland keeps place-level (sumlev 160) handling in the ACS scripts, not county-level. It's a town, not a county, so it has no county-level record to substitute.

## PUMS record types (`r/pums/pums_prep.R`)

- `data/pums_hh.rds` carries two record types, separated by `record_type`:
  `"Occupied household"` (one row per householder) and `"Vacant for rent"`
  (one row per vacant rental unit). Every downstream script must filter on
  it. `pums_ami.R` bands occupied households only; `pums_gap.R` reads the
  vacant rows as the supply side of the affordable-and-available gap.
- **`TEN == "b"` covers two unrelated things** and the split test is
  `!is.na(VACS)`. A vacant unit has a vacancy-status code and no person
  record at all, because `pums_collect.R` pulls vacant units through a
  housing-only supplemental call — `SPORDER`, `PWGTP`, `NP`, and every
  person field are NA. A group-quarters person has the reverse: a real
  person record and no `VACS` code, because a GQ resident has no housing
  tenure. Group quarters are dropped. `pums_prep.R` section 10b asserts
  that `!is.na(VACS)` and `is.na(SPORDER)` pick out the same rows.
- **Vacant-for-rent means `VACS == "1"` only.** That is the code Census
  labels "for rent," and it is the same convention this file already
  records for `r/chas.R` Table 17B: HUD's published affordability
  denominator is "renter-occupied or vacant-for-rent," not occupied-only
  (Joice, "Measuring Housing Affordability," *Cityscape* 16:1, 2014).
  `VACS == "2"` (rented, not occupied) is excluded even though it carries
  an asking rent, because a unit already rented is not available to a
  household still searching — the same reading Census uses for its own
  rental vacancy rate. Codes 3, 4, 5, and 7 (for sale, sold, seasonal,
  other vacant) are not rental supply. HUD tabulates Table 17B itself, so
  the exact `VACS` mapping behind it cannot be verified from this repo;
  what matches is the concept, not a verified code list.
- **No household-level field is zero-filled on a vacant row.** Tenure,
  household size, income, housing cost, cost burden, race group, and earner
  count are all NA. A zero income would band a vacant unit into Below 30%
  AMI, and a zero household size would break the HUD family-size join.
- **Four rent columns, and they are not interchangeable.** `housing_cost`
  is `GRNTP` on an occupied renter row — gross rent, utilities included, and
  the basis for every cost-burden figure in the report. `contract_rent` is
  `RNTP` on that same row — contract rent, utilities excluded. `asking_rent`
  is `RNTP` on a vacant-for-rent row, so it is contract rent too.
  `asking_rent_gross` is that asking rent plus a bedroom-level utility
  differential, which puts a vacant unit on a gross-rent basis. `pums_gap.R`
  compares `housing_cost` against `asking_rent_gross`, so both sides of the
  gap are gross rent. `contract_rent` and `asking_rent` were added
  2026-09-09, when `pums_collect.R` started requesting `RNTP` in the main
  call; before that, `RNTP` was NA on all 21,066 occupied rows.
  `asking_rent_gross` followed later the same day.
- **The utility differential is measured from the file, in section 7a.** It
  is the survey-weighted median of `housing_cost` minus `contract_rent`
  among occupied cash renters, by bedroom count, in 2024 dollars: **$82 /
  $96 / $156 / $237 / $324 / $330** for 0 through 5-or-more bedrooms.
  Weighted, because the figure describes the rental stock and `WGTP` is what
  turns a sample of records into the stock — the unweighted studio cell
  reads $70 against $82 weighted. Median, because the mean sits above the
  75th percentile in every bedroom cell and HUD's own allowances are typical
  costs. Five or more bedrooms share one cell, because the 6-bedroom cell
  reads $158 on 10 records and sits below the 5-bedroom $330; collapsed, the
  cell holds 49 records, reads $330, and the series rises across every step
  without smoothing. Region-wide rather than by locality, checked rather
  than assumed: the three localities read $136, $163, and $170 across all
  bedroom counts, a $34 spread narrower than the interquartile range inside
  any single bedroom cell, and the cells that would carry a locality
  differential are too thin — 6-15 records at 5 bedrooms, 1-5 at 6. The
  column is populated on the 231 vacant rows and NA everywhere else; section
  10b asserts both, and asserts it exceeds `asking_rent` on every row.
- **`bedrooms` (`BDSP`) is populated on both record types.** The vacant
  supplement requests it as of 2026-09-09, so a bedroom-based rent ceiling
  can reach the supply side. A studio codes as 0, which is a real value.
- **The vacant supplemental call still requests no `ADJHSG`**, so `pums_prep.R`
  recovers the survey year from the `SERIALNO` prefix (a 2020+ PUMS
  `SERIALNO` begins with its four-digit survey year) and looks the factor
  up from the occupied records in the same file. That puts `asking_rent`
  in 2024 dollars without a re-pull. Section 10 gates the lookup at all
  five years.

## Rental gap (`r/pums/pums_gap.R`)

The method is NLIHC-style affordable-and-available, on the Joice (2014) Exhibits
6-7 definition the CHAS section below already records. A unit is **affordable**
at a threshold when its rent is at or below 30% of that threshold's monthly
income limit. It is **available** when it is affordable and is either
vacant-for-rent or occupied by a renter household at or below that same
threshold. Shortage is renter households minus available units, so a positive
figure is a deficit — the same sign convention as `chas_gap`. No FMR and no
CoStar enters; `GRNTP`, `RNTP`, and `hh_income` carry the whole calculation.

Six decisions Jonathan settled on 2026-09-09. Decision 1 was revised once and
decision 2 twice, all later the same day; the superseded wording is in git
history and in the LOG.md entries for the earlier runs.

- **The rent threshold uses HUD's bedroom-based generic household size.**
  Revised 2026-09-09. `pums_collect.R` now requests `BDSP` in the vacant
  supplement, so bedroom count is populated on both record types and the
  fixed-3-person workaround is retired. The occupancy standard is 1.5 persons
  per bedroom with a studio at 1 person — HUD's own rule for its LIHTC and HOME
  rent limits, and the RHUD convention behind Joice (2014). Half-person sizes
  are interpolated linearly between the whole-person HUD limits, which is what
  HUD itself does for a 1-bedroom. Sizes cap at 8, the largest HUD publishes,
  so 6 bedrooms and above share a ceiling. A missing `BDSP` falls back to the
  2-bedroom row, whose generic size is 3 persons — the superseded rule, applied
  per record. Nothing in the current file uses the fallback.
- **Both sides of the rent comparison are gross rent.** Revised twice on
  2026-09-09; this is the third and current version. The occupied side is
  `housing_cost` (`GRNTP`), the real gross rent each renter reported. The vacant
  side is `asking_rent_gross` — the `RNTP` asked plus the bedroom-level utility
  differential recorded in the PUMS record types section above. Both are
  `ADJHSG`-adjusted to 2024 dollars. The ceilings are unchanged.
  The reason is that a ceiling set at 30% of an income limit is a gross-rent
  ceiling: 30% of income is meant to cover rent plus utilities. HUD makes the
  same correction in the opposite direction for its LIHTC and HOME rent limits,
  subtracting a utility allowance from the ceiling to give a maximum contract
  rent. Applying it to the asking rent instead leaves the ceilings untouched and
  leaves every occupied record's real `GRNTP` in place; the alternative re-prices
  all 144,811 units through an imputation and discards 21,066 real gross rents.
  Gross rent is also the basis NLIHC, CHAS, and HUD publish on, so `chas_gap`
  and this frame are comparable again.
  The two superseded versions, in order: the first run compared contract rent on
  the vacant side against gross rent on the occupied side, because `RNTP` was
  absent from the main pull; the second put both sides on contract rent after
  `pums_collect.R` added `RNTP` to the main call, which fixed the mismatch
  between the two sides and left a new one against the ceiling.
- **Both band readings publish in one frame.** `basis == "Cumulative"` carries
  the five at-or-below thresholds (30/50/80/100/120% AMI), which is the NLIHC
  headline and what the 2022 baseline's figures measure. `basis == "Discrete"`
  carries the six `pums_ami.R` bands for the renter-competition table.
- **No-cash-rent renters are out of both sides.** Their `GRNTP` is NA, so the
  unit cannot be priced into any band, and counting the household as demand
  with no priceable unit would inflate the gap. The excluded weighted total
  (3,390 households) is reported on its own, the way `chas.R` reports
  `renters_income_not_computed`.
- **Geography is pooled core-3 plus the three localities,** matching
  `pums_ami.R`. Hanover and the secondary counties never get a PUMS estimate.
- **The demand-side band comes straight from `pums_ami.rds`,** which bands each
  household on its own actual-size income limit. The asymmetry against the
  generic-size rent threshold is deliberate and mirrors CHAS, where Table 8's
  income bands use actual household size while the RHUD rent tiers use a
  generic size.

**The 80/100/120% AMI figures still should not be read as a shortage measure,
and none of the three revisions above changed that.** The 80% AMI cumulative
shortage was 858 units under the first method, -4,601 under the contract-rent
version, and **648** now. Holding the rent measure at gross rent and changing
only the threshold basis moves it to 296, so the bedroom-based ceiling was never
what was wrong. The contract-rent version drove it negative, because contract
rent is about $155 a month below gross rent on the occupied side and the
occupied side is 94% of the stock; putting both sides on gross rent brings it
back to roughly where the first run had it.

The 80% AMI ceiling runs $1,590 for a studio to $2,634 for a 4-bedroom, and
almost the whole Richmond rental stock is priced under it. That is a fact about
the region, not an artifact of either rule. Above 50% AMI the measure reports
whether the stock clears a high rent ceiling, which it does; it does not report
whether renters can find housing. **The 30% and 50% AMI figures carry the
finding.** The same caution applies to the discrete rows above 80% AMI, where a
positive "shortage" reflects higher-income renters renting below their band
rather than any deprivation.

**The utility-allowance question is settled, and the answer is the third
version of decision 2 above.** Jonathan chose to impute a gross rent on the 231
vacant rows and leave the ceilings alone, in place of subtracting an allowance
from all five ceilings and re-pricing all 144,811 units. Both repairs put the
comparison on one basis; only this one keeps every occupied record's real
`GRNTP`.

**No comparison to the 2022 baseline is treated as usable.** The 30% AMI figure
lands at 23,788 against the 2022 "over 24,000", but four things break the
comparison beyond the standing vintage difference: the 2022 "region" is the 4
primary localities while this is core-3, the 2022 figure came from a different
method, the method on this side has now been revised three times, and the 2022
source states both 2015 and 2019 as 38,778 despite a stated +1,220 increase
(`r/baseline.R`'s own transcription note). `pums_gap.R` section 9a still prints
the comparison, and it is neither a gate nor a finding.

## Fact-sheet gap decomposition (`r/pums/pums_gap_sheet.R`)

The print fact sheets for Richmond, Henrico, and Chesterfield are the authoritative presentation of the PUMS rental gap, and `gaps.qmd` section 1 is built on them (decided 2026-12-09; PHA is satisfied with how the sheets present and calculate the figures). `pums_gap_sheet.R` recombines `pums_gap`, `pums_gap_occupancy`, and `pums_ami_bands` into one row per locality at the at-or-below-50%-AMI cut, plus a core-3 total that is the sum of the three localities. It reproduces all 24 printed components exactly (the script logs the comparison).

- **Definitions.** `need` is renters at or below 50% AMI (the `pums_gap` renter count). `occupied_below` is the `pums_gap` "available" figure, which includes vacant-for-rent units. `occupied_higher` is `units_occupied_above`. `not_built` is need minus affordable units. `gap` is the cost-burdened renter count at or below 50% AMI. `burdened_mismatch` is `occupied_below` minus `pay_affordable`; `burdened_shortage` is `gap` minus `burdened_mismatch`.
- **The gap is a cost-burden measure, not a unit shortage.** The NLIHC-style shortage (renters minus available) equals the sheet's "burdened: shortage" component by construction (10,163 / 9,864 / 6,493), and the sheet's gap adds the "mismatch" renters on top of it. The split is a residual identity: it treats every not-burdened renter at or below 50% AMI as sitting inside the available set. Tested 2026-12-17 against the household records: a direct count gives 18,251 burdened renters inside the affordable set and 26,938 outside it, against 18,669 and 26,520 from the identity. Richmond is furthest off (9,489 and 10,721 against 10,047 and 10,163). The sheet figures stand.
- **Cumulative thresholds are not additive.** The at-or-below-30% and at-or-below-50% rows in `pums_gap` overlap; summing them double counts. This is how a reader can reach a wrong "21,090" for Richmond (10,930 + 10,160).
- **Denominator difference.** `pums_ami_bands` counts 25,764 Richmond renters at or below 50% AMI against 25,091 in `pums_gap`; the 673 difference is no-cash-rent renters, whom `pums_ami_bands` folds into "not burdened". The sheet takes need from `pums_gap` and removes those renters from `pay_affordable` (5,554 - 673 = 4,881). The gap is unaffected.
- **Zero-income renters sit in `pay_affordable`.** Cost burden cannot be calculated on zero or negative income, and `pums_ami.R` folds those households into "not burdened". They are 2,979 of the 8,620 households shown as paying affordable rents (Richmond 1,484, Henrico 773, Chesterfield 722; column `zero_income`). The printed counts are kept so the chapter ties to the sheets, and `gaps.qmd` notes the number (decided 2026-12-17).
- **Gap figure colors.** `fig-gap-flow` and `fig-gap-locality` use the print sheets' colors (red `#e76f52`, plus blue, green, and orange at reduced opacity) rather than `pha_pal` alone. This is a one-off for these two figures.
- **What `gaps.qmd` no longer shows.** The 30% AMI view, the discrete-band competition table, the vacant/occupied split of affordable units, and the "Since 2022" callout were dropped from section 1 so every number a reader sees ties to a fact sheet. The vacant split is the main one: the sheet's "occupied by renters below 50% AMI" includes vacant units. Those figures remain in `pums_gap.rds` and `pums_gap_occupancy.rds`. No 2022 comparison is usable anyway (see the rental gap section above).

## CHAS (`r/chas.R`)

- Vintage is 2018-2022 5-year estimates throughout. Table variable positions
  (`T7_est*`, `T8_est*`, `T18A_est*`, `T18B_est*`, `T18C_est*`, `T17A_est*`,
  `T17B_est*`) are resolved from
  `data/raw/chas/CHAS-data-dictionary-18-22.xlsx` at run time, never
  hardcoded — re-verify the dictionary's sheet/column structure before
  reusing this pattern against a different CHAS vintage.
- Geography is the 8 `rr` counties plus `ashland`, same as the rest of
  `chas.R` — not the primary/secondary split used in regional narrative
  chapters.
- `chas_cb` (Table 7) is unchanged cost burden by AMI band and tenure.
  `chas_gap` (Tables 8, 18C, 17B) is the renter-only, 30%-AMI shortage and
  burden-rate data behind a fact-sheet infographic, long/tidy (one row per
  `geoid` x `measure`).
- `fact_sheet_chas` (Tables 8 both tenures, 18A, 18B, 18C, 17A, 17B) is a
  second, wide (one row per locality) gap output covering the 6 localities
  with no PUMS-based gap estimate: Hanover, Goochland, Powhatan, New Kent,
  Charles City, and Ashland. It differs from `chas_gap` in two ways:
  - **Combined tenure.** Owner and renter households are summed, using
    Tables 18A (owner with a mortgage) and 18B (owner with no mortgage) for
    occupied owner stock and Table 17A for vacant-for-sale stock, alongside
    the existing 18C/17B renter stock. Table 8's owner rows (previously
    unused) supply owner-side need.
  - **50%-AMI threshold, not 30%.** CHAS's owner value tiers (VHUD) start at
    50% of area median with no 30% break, so 50% is the only cumulative cut
    that works for both tenures. The renter side sums the `<=RHUD30` and
    `RHUD30-50` tiers to match.
  - Per locality, it reports: `need` (households at or below 50% AMI),
    `stock_occupied` (occupied units priced at or below the 50%-AMI tier,
    any occupant income), `stock_vacant` (same tier, vacant),
    `already_affordable` (occupied units in `stock_occupied` whose occupant
    is also at or below 50% AMI), `occupied_higher_income`
    (`stock_occupied` minus `already_affordable`), `needed_not_built`
    (`need` minus `stock_occupied` plus `stock_vacant`), `gap` (`need` minus
    `already_affordable`), and a cost-burden rate computed from Table 7 over
    the same combined-tenure, `<=50%`-AMI population — combined plus
    owner-only/renter-only subtotals throughout. `occupied_higher_income`
    plus `needed_not_built` plus `stock_vacant` equals `gap`; `gap` equals
    `need` only when `stock_vacant` is zero.
  - This methodology was reverse-engineered from a New Kent print fact sheet
    Jonathan built in Canva before this script existed (need 1,435; already
    affordable 409; occupied by higher earners 500; needed but not built
    526; total gap 1,026) and reproduces those figures exactly. `chas.R`'s
    validation block logs a comparison against them as a non-gating,
    internal cross-check (not a HUD-published benchmark).
  - Reuses `already_affordable`'s naming even though a vacant unit has no
    occupant to be "already" housed — `already_affordable` covers occupied
    units only; vacant affordable stock is its own reported figure and folds
    into `needed_not_built` (it reduces how much still needs to be built)
    but not into `already_affordable` or `occupied_higher_income`.
- **"Not computed" households** (Table 8's zero/negative-income category) are
  excluded from every `chas_gap` denominator — shortage, occupant split, and
  burden rate all use only households with a computed burden status. Reported
  as its own `renters_income_not_computed` measure for transparency, never
  summed into anything else.
- **`homes_lowest_rent_tier` includes vacant-for-rent units** (Table 17B), not
  occupied units only. This matches HUD's own published affordability-stock
  convention — Joice, "Measuring Housing Affordability," *Cityscape* 16:1
  (2014), reports "renter-occupied or vacant-for-rent" as the affordability
  denominator, not occupied-only. The occupant-income split
  (`homes_occupied_lowest_income` / `homes_occupied_higher_income`)
  necessarily covers occupied units only, since a vacant unit has no occupant
  to classify.
- `chas_gap` reports both a simple stock-count shortage (`shortage_homes`)
  and an availability-adjusted shortage (`shortage_homes_available`). This is
  HUD's own standard distinction, not a novel addition: the same Joice (2014)
  article's Exhibits 6-7 compute "affordable" vs. "affordable **and
  available**" units, where available means vacant or occupied by a
  household at or below the income threshold in question.
- Table 8 and Table 18C renter-household totals will not match exactly — they
  are correct within their own tabulation universe (Table 8: all occupied
  units; Table 18C: renter-occupied only), and `chas.R`'s validation block
  logs this rather than treating it as an error.
- **Known, unresolved limitation:** HUD's RHUD30/50/80 rent-affordability
  thresholds (Table 18C/17B's rent tiers) are pegged to a *generic* household
  sized to the unit's bedroom count — HUD's own bedroom-based adjustment
  factors run from 0.70x for a studio up to 1.16x+ for 4+ bedrooms (Joice
  2014) — not to the actual size of the household compared against in Table
  8's HAMFI income bands. A small and a large household in the same "≤30%
  HAMFI" band are measured against the same rent threshold even though their
  real affordability constraint differs by family size. This is inherent to
  how CHAS defines RHUD and is not something `chas.R` can correct; it is
  stated as a caveat in `data-notes.qmd` instead.

## Baselines

- 2022 baselines are transcribed from the rendered `rrh-framework` site (`<hda>\rrh-framework\docs\`) only. Never recompute them from raw data and never re-fetch them. The 2022 numbers are the published record; recomputing them would produce a different report than the one being compared against.

## Chart and deliverable scope

- Static ggplot only. No ggiraph, girafe, plotly, or leaflet interactivity. The 2022 report's ggiraph interactivity is not carried forward, and this cycle's deliverable includes a PDF.
- Print fact sheets are produced in Canva (`pdf/2026_pha_local_summaries.pdf`) and are the source of truth for locality figures. The Quarto locality pages (`local-*.qmd`) are the detailed web companion: they reproduce the sheets' numbers and add context.

## Local summary pages

- **One template, nine pages.** Each `local-*.qmd` sets `geo` and three YAML flags (`gap_pums`, `rent_costar`, `show_assisted`), then includes `_local-template.qmd`. All numbers come from `data/local_summary.rds` (`r/local_summary.R`); the template asserts the flags match that file's `gap_method`, `rent_source`, and `show_assisted` columns.
- **Benchmark is the region only** (the eight `rr` localities). Counts are summed. Medians are never summed: price comes from the MLS "Richmond Region" series, rent from CoStar "Richmond region", and the region's median household income is left blank.
- **Rent source split.** Richmond, Chesterfield, Henrico, and Hanover use CoStar average asking rent (Q2 2020 to Q2 2026) with an inventory and vacancy table. Charles City, Goochland, New Kent, and Powhatan use ACS B25064 median gross rent (2016-2020 to 2020-2024 5-year vintages), with no region comparison because the two rent bases differ.
- **Gap method split.** Richmond, Chesterfield, and Henrico use the PUMS renter gap at or below 50% AMI (`pums_gap_sheet.rds`). The other localities use CHAS owners and renters combined (`fact_sheet_chas.rds`). The two are not comparable.
- **CHAS netting rule.** When `needed_total` (needed but not built) is zero or negative (Charles City, Powhatan, Ashland), drop that component and show higher-income occupancy as need minus already-affordable, so it equals the gap. A table footnote explains the netting. Hanover, New Kent, and Goochland show `occupied_higher_income_total` and `needed_total` as published.
- **Display basis follows the PDF.** Prices round to the nearest $100 and rents to the nearest dollar before incomes and percent changes are derived. Income needed to buy runs through `r/affordcalc.R` at the latest PMMS rate and lands within $100 of the PDF values.
- **Assisted housing** (HUD programs, NHPD expirations) renders only for Richmond, Chesterfield, Henrico, and Hanover.
- **No "Since 2022" callouts** on local pages.

## Out of scope this cycle

Don't build these without a new decision from Jonathan:

- LODES/commuting analysis, QCEW wage analysis (OEWS covers wages this cycle)
- Any interactivity — see Chart and deliverable scope above
- PUMS locality estimates for Hanover or the secondary counties
- Re-computing the 2022 baselines
- Fetching a reference repo, prior-cycle source, or methodology document from the live web — every reference is local. (This is separate from CLAUDE.md's Data-fetch rule, which governs approved API and manual-download sources for report data itself.)

Rule of thumb: if it doesn't serve a chapter figure, a documented method, or a planned data output, it's scope creep.
