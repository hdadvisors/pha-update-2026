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
- **`asking_rent` is contract rent, not gross rent.** PUMS `RNTP` is the
  monthly rent asked and excludes the utilities that `GRNTP` includes for
  an occupied renter. `pums_gap.R` has to account for that before comparing
  an asking rent against an occupied gross rent or a gross-rent
  affordability threshold.
- **The vacant supplemental call requests no `ADJHSG`**, so `pums_prep.R`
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

Six decisions Jonathan settled on 2026-09-09:

- **The rent threshold uses a fixed 3-person income limit.** 30% of the annual
  3-person HUD FY2026 limit, divided by 12. Neither alternative can be applied
  to both sides of the ratio. `BDSP` is NA on all 231 vacant rows, because
  `pums_collect.R`'s supplemental call does not request it, so HUD's
  bedroom-based generic size (the RHUD approach) cannot reach the supply side
  without a re-pull. A vacant unit has no occupant, so an occupant-actual-size
  rule cannot reach it either. A fixed size is the only rule that prices an
  identical rent identically wherever it appears.
- **Contract rent and gross rent are used as they arrive, and caveated.** The
  vacant side's `asking_rent` is `RNTP` and excludes the utilities that an
  occupied renter's `GRNTP` includes, so vacant-unit affordability is
  overstated. `RNTP` is NA on all 21,066 occupied rows, so no utility
  differential can be computed from the cached file, and no allowance is
  imputed. Vacant units are 6.0% of the in-scope rental stock, which bounds the
  bias. A re-pull with `BDSP` and occupied `RNTP` would fix this and the
  threshold-basis limitation together; it is not done.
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
  fixed 3-person rent threshold is deliberate and mirrors CHAS, where Table 8's
  income bands use actual household size while the RHUD rent tiers use a
  generic size.

**The fixed 3-person threshold is generous above 50% AMI, and the 80/100/120%
figures should not be read as a shortage measure.** 30% of the 3-person limit
is $2,044 a month at 80% AMI, which 83% of the region's rental stock meets, so
the cumulative shortage collapses to 858 units at 80% AMI and goes negative at
100% and 120%. Those cells are arithmetically correct and carry CVs of 105.3,
11.9, and 10.5. They measure whether the stock is priced under a high rent
ceiling, not whether renters can find housing. The 30% and 50% AMI figures are
the ones that carry the finding. The same caution applies to the discrete rows
above 80% AMI, where a positive "shortage" reflects higher-income renters
renting below their band rather than any deprivation.

**No comparison to the 2022 baseline's 80% AMI gap.** Three things break it
beyond the standing vintage difference: the 2022 "region" is the 4 primary
localities while this is core-3, the 2022 figure came from a different method,
and the 2022 source states both 2015 and 2019 as 38,778 despite a stated +1,220
increase (`r/baseline.R`'s own transcription note). The 30% AMI comparison is
close enough to log as narrative — 23,904 against "over 24,000" — and is still
not a gate.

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
