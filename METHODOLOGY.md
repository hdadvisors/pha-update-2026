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
- **Three rent columns, and they are not interchangeable.** `housing_cost`
  is `GRNTP` on an occupied renter row — gross rent, utilities included, and
  the basis for every cost-burden figure in the report. `contract_rent` is
  `RNTP` on that same row — contract rent, utilities excluded. `asking_rent`
  is `RNTP` on a vacant-for-rent row. `pums_gap.R` compares `contract_rent`
  against `asking_rent`, so both sides of the gap are one measure. Added
  2026-09-09, when `pums_collect.R` started requesting `RNTP` in the main
  call; before that, `RNTP` was NA on all 21,066 occupied rows.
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

Six decisions Jonathan settled on 2026-09-09. The first two were revised later
the same day, after the re-pull described below; the original wording is in
git history and in the LOG.md entry for the first run.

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
- **Both sides of the rent comparison are contract rent.** Revised 2026-09-09.
  `pums_collect.R` now requests `RNTP` in the main call, so it is populated on
  all 5,287 occupied cash-renter rows as well as the 231 vacant ones. The gap's
  affordability test compares `contract_rent` (rent paid) against `asking_rent`
  (rent asked), both `ADJHSG`-adjusted to 2024 dollars. No utility allowance is
  imputed and the two sides no longer differ by measure. `housing_cost`
  (`GRNTP`) still carries every cost-burden figure in the report. The old
  mismatch was worth $155 a month at the median and rises with unit size, from
  $70 on a studio to $330 on a 5-bedroom.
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
and the two revisions above did not change that.** This was the reason for the
re-pull, and it did not work. The 80% AMI cumulative shortage was 858 units
under the old method; it is now **-4,601**. Holding the rent measure at gross
rent and changing only the threshold basis moves it to 296, so the
bedroom-based ceiling is not what was wrong. Switching to contract rent is what
moves the figure, and it moves it further negative, because contract rent is
about $155 a month below gross rent on the occupied side and the occupied side
is 94% of the stock.

The 80% AMI ceiling runs $1,590 for a studio to $2,634 for a 4-bedroom, and
almost the whole Richmond rental stock is priced under it. That is a fact about
the region, not an artifact of either rule. Above 50% AMI the measure reports
whether the stock clears a high rent ceiling, which it does; it does not report
whether renters can find housing. **The 30% and 50% AMI figures carry the
finding.** The same caution applies to the discrete rows above 80% AMI, where a
positive "shortage" reflects higher-income renters renting below their band
rather than any deprivation.

**One method change would make the contract-rent comparison coherent, and it is
not made.** Comparing a contract rent against a ceiling derived from 30% of
income is an apples-to-oranges test: 30% of income is meant to cover rent plus
utilities. HUD resolves this in its own LIHTC and HOME rent limits by
subtracting a utility allowance from the ceiling, giving a maximum *contract*
rent. That allowance is now computable from the file — the median
gross-minus-contract differential by bedroom count is $70 / $93 / $154 / $237 /
$300 / $330 for 0 through 5 bedrooms. Applying it moves the 80% AMI shortage to
-2,012 (CV 32.8) and the 30% AMI shortage to 23,972, which lands within 0.1% of
both the old method's 23,904 and the 2022 baseline's 24,000. This is a seventh
method decision and belongs to Jonathan, so `pums_gap.R` does not do it.

**No comparison to the 2022 baseline's 80% AMI gap.** Three things break it
beyond the standing vintage difference: the 2022 "region" is the 4 primary
localities while this is core-3, the 2022 figure came from a different method,
and the 2022 source states both 2015 and 2019 as 38,778 despite a stated +1,220
increase (`r/baseline.R`'s own transcription note). The 30% AMI comparison is
close enough to log as narrative — 22,088 against "over 24,000", a change of
-8.0% — and is still not a gate. Most of that -8.0% is the contract-rent
switch: at 30% AMI it moves 5,849 more units under the ceiling, of which 1,816
become available. The bedroom-based ceiling accounts for about 180 units of
it.

## CHAS (`r/chas.R`)

- Vintage is 2018-2022 5-year estimates throughout. Table variable positions
  (`T7_est*`, `T8_est*`, `T18C_est*`, `T17B_est*`) are resolved from
  `data/raw/chas/CHAS-data-dictionary-18-22.xlsx` at run time, never
  hardcoded — re-verify the dictionary's sheet/column structure before
  reusing this pattern against a different CHAS vintage.
- Geography is the 8 `rr` counties plus `ashland`, same as the rest of
  `chas.R` — not the primary/secondary split used in regional narrative
  chapters.
- `chas_cb` (Table 7) is unchanged cost burden by AMI band and tenure.
  `chas_gap` (Tables 8, 18C, 17B) is the renter-shortage and burden-rate data
  behind a fact-sheet infographic, long/tidy (one row per `geoid` x
  `measure`).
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
- Print fact sheets are produced in Canva. The Quarto locality pages (`local-*.qmd`) are source reference for that process, not the print deliverable itself.

## Out of scope this cycle

Don't build these without a new decision from Jonathan:

- LODES/commuting analysis, QCEW wage analysis (OEWS covers wages this cycle)
- Any interactivity — see Chart and deliverable scope above
- PUMS locality estimates for Hanover or the secondary counties
- Re-computing the 2022 baselines
- Fetching a reference repo, prior-cycle source, or methodology document from the live web — every reference is local. (This is separate from CLAUDE.md's Data-fetch rule, which governs approved API and manual-download sources for report data itself.)

Rule of thumb: if it doesn't serve a chapter figure, a documented method, or a planned data output, it's scope creep.
