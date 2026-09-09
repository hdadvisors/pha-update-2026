# pums_prep.R ----
# What:   Builds the analysis-ready housing-unit frame from the raw PUMS pull. Joins the
#         80 housing replicate weights, drops group-quarters person records, keeps
#         vacant-for-rent units as a second record type, adds the locality/core-3
#         geography columns, and derives tenure, income, housing cost, contract rent,
#         bedrooms, cost burden, householder race group, and household earner count.
# Source: data/pums_raw.rds and data/pums_wgt.rds (r/pums/pums_collect.R).
# Units:  One row per occupied household (SPORDER == 1) plus one row per vacant-for-rent
#         unit. `record_type` separates the two, and every downstream script must filter
#         on it. Both types use WGTP with WGTP1-80 for replicate standard errors. No
#         person-level frame is produced — the only person-level input needed downstream
#         is the earner count, which is collapsed to the household row in section 5.
# Types:  TEN == "b" covers two unrelated things, split in section 4. A vacant unit has a
#         VACS vacancy code and no person record at all; a group-quarters person has a
#         person record and no VACS code. Group quarters are dropped, as before. Of the
#         vacant units, only VACS == "1" (for rent) is kept — the available rental supply
#         side of pums_gap.R's affordable-and-available gap. Every household-level field
#         (income, tenure, cost burden, size, race group, earners) is NA on a
#         vacant-supply row, because a vacant unit has no household, and `asking_rent`
#         carries its rent instead.
# Rents:  Four rent columns, and they are not interchangeable. `housing_cost` is GRNTP
#         for an occupied renter — gross rent, utilities included. `contract_rent` is
#         RNTP on that same row — contract rent, utilities excluded. `asking_rent` is
#         RNTP on a vacant-for-rent row, so it is contract rent too. `asking_rent_gross`
#         is that asking rent plus the bedroom-level utility differential measured on the
#         occupied side, which puts a vacant unit on a gross-rent basis (section 7a).
#         pums_gap.R prices supply on `asking_rent_gross` against demand on
#         `housing_cost`, so both sides of the rental gap are gross rent.
# Beds:   `bedrooms` (BDSP) is populated on both record types, which lets pums_gap.R set
#         a bedroom-based generic household size on the supply side.
# Output: data/pums_hh.rds
# No CSV: this is an intermediate microdata frame carrying 80 replicate weight columns.
#         export_csv() pairs live on the aggregated outputs (pums_ami.R, pums_gap.R).

## 1. Setup ----

library(tidyverse)
library(tidycensus)
library(srvyr)
source("_common.R") # puma_core3, puma_locality, pha

pums_raw <- read_rds("data/pums_raw.rds")
pums_wgt <- read_rds("data/pums_wgt.rds")

message("Raw person records: ", nrow(pums_raw))

## 2. Join housing replicate weights ----
# Take only the numbered replicate columns from the weights file. WGTP and PWGTP already
# arrive on pums_raw, so pulling them again would produce .x/.y suffixes. Keys are
# equal-named on both sides, which avoids the join_by() column-dropping gotcha.

rep_wgt_housing <- pums_wgt |>
  select(SERIALNO, SPORDER, matches("^WGTP\\d+$"))

pums_joined <- pums_raw |>
  left_join(rep_wgt_housing, by = join_by(SERIALNO, SPORDER))

stopifnot(nrow(pums_joined) == nrow(pums_raw))

## 3. Geography columns ----
# `locality` labels only the core-3 PUMAs, which tile cleanly into Chesterfield, Henrico,
# and Richmond city. The two mixed outer PUMAs (08501, 14501) get NA, because no locality
# can be isolated from them (METHODOLOGY.md, Geography and PUMS). `core3` is the filter
# flag every downstream script uses in place of re-listing PUMA codes.

pums_geo <- pums_joined |>
  mutate(
    locality = unname(puma_locality[PUMA]),
    core3 = PUMA %in% puma_core3,
    .after = PUMA
  )

## 4. Record types: occupied households and vacant-for-rent supply ----
# TEN == "b" marks two different kinds of record, and they need opposite treatment. A
# vacant housing unit carries a VACS vacancy-status code and no person record (SPORDER,
# PWGTP, and every person field are NA, because pums_collect.R pulls vacant units through
# a housing-only supplemental call). A group-quarters person carries a person record and
# no VACS code, because a GQ resident has no housing tenure. `!is.na(VACS)` is therefore
# the test that separates them; section 10 asserts it agrees with `is.na(SPORDER)`.
#
# Group quarters are dropped, as they were before this amendment — a GQ resident is not a
# household and belongs in no household estimate.
#
# Of the vacant units, only VACS == "1" (for rent) is kept. That is the supply side of
# pums_gap.R's affordable-and-available rental gap, and it follows the convention
# METHODOLOGY.md already records for r/chas.R Table 17B: HUD's own published
# affordability denominator is "renter-occupied or vacant-for-rent," not occupied-only
# (Joice, "Measuring Housing Affordability," Cityscape 16:1, 2014). VACS == "2" (rented,
# not occupied) is excluded even though it also carries an asking rent, because a unit
# already rented is not available to a household still searching — the same reading
# Census uses for its own rental vacancy rate. The for-sale, sold, seasonal, and other
# vacant codes (3, 4, 5, 7) are not rental supply and are dropped with the rest.

vacancy_levels <- c("For rent")

pums_typed <- pums_geo |>
  mutate(
    is_vacant_unit = TEN == "b" & !is.na(VACS),
    is_gq_person = TEN == "b" & is.na(VACS)
  )

n_gq <- sum(pums_typed$is_gq_person)
n_vac_all <- sum(pums_typed$is_vacant_unit)

message("\nTEN == 'b' records by kind:")
message("  group-quarters persons (dropped): ", n_gq)
message("  vacant housing units: ", n_vac_all)
pums_typed |>
  filter(is_vacant_unit) |>
  count(VACS, name = "records") |>
  arrange(VACS) |>
  as.data.frame() |>
  print(row.names = FALSE)

pums_occ <- pums_typed |>
  filter(!is_gq_person) |>
  filter(!is_vacant_unit | VACS == "1") |>
  mutate(
    record_type = factor(
      if_else(is_vacant_unit, "Vacant for rent", "Occupied household"),
      levels = c("Occupied household", "Vacant for rent")
    ),
    vacancy_status = factor(
      recode_values(VACS, "1" ~ "For rent", default = NA_character_),
      levels = vacancy_levels
    ),
    .after = core3
  )

message(
  "\nKept vacant-for-rent units (VACS == '1'): ",
  sum(pums_occ$record_type == "Vacant for rent"),
  " | dropped other vacancy statuses: ",
  n_vac_all - sum(pums_occ$record_type == "Vacant for rent")
)

## 5. Household earner count ----
# Computed on person rows before the collapse to householders. A person counts as an
# earner with at least $5,000 in wage plus self-employment income — the threshold carried
# over from the FAAR PUMS engine.

pums_earners <- pums_occ |>
  mutate(
    hh_earners = if_else(
      record_type == "Occupied household",
      sum(coalesce(WAGP, 0) + coalesce(SEMP, 0) >= 5000),
      NA_integer_
    ),
    .by = SERIALNO
  )

## 6. Collapse to one row per housing unit ----
# Occupied units collapse to the householder row. A vacant unit is already one row and
# has no SPORDER at all, so it passes through untouched.

pums_hh_base <- pums_earners |>
  filter(record_type == "Vacant for rent" | SPORDER == 1)

message(
  "\nHousing-unit records: ", nrow(pums_hh_base),
  " (occupied households ", sum(pums_hh_base$record_type == "Occupied household"),
  ", vacant for rent ", sum(pums_hh_base$record_type == "Vacant for rent"), ")"
)

## 7. Derived household variables ----
# Dollar handling. A 5-year PUMS file reports HINCP, GRNTP, and SMOCP in the dollars of
# each record's own survey year, so every dollar level is put in 2024 dollars first:
# ADJINC for income, ADJHSG for housing cost, both stored as 7-digit integers that divide
# by 1e6 to give the factor. `hh_income` and `housing_cost` are the adjusted values, and
# every downstream script — AMI banding, the affordability test — reads those.
#
# Cost burden is the one exception. It is a ratio of two same-year quantities, so it is
# computed from the nominal values, where ADJINC and ADJHSG cancel exactly. Adjusting
# first would apply two slightly different factors to the numerator and denominator and
# pull the ratio away from Census's own GRPIP/OCPIP, which section 10c checks against.
#
# Cost burden is computed rather than read from GRPIP/OCPIP so the arithmetic is visible
# and identical across tenures.
#
# Vacant-for-rent rows carry no household field at all. Tenure, size, income, housing
# cost, and cost burden all resolve to NA on their own, because TEN is "b" and NP, HINCP,
# GRNTP, and SMOCP are NA on a housing-only supplemental record. Nothing is coerced to
# zero — a vacant unit has no income, and a zero would band it into the bottom AMI tier.
# `asking_rent` carries RNTP in its place.
#
# RNTP is not NA outside the cash-renter universe — it arrives as a hard 0 on every
# owner-occupied row and on all 221 no-cash-rent renter rows. A 0 there is an absence of
# rent, not a rent of zero, so `contract_rent_nominal` is gated on tenure_detail ==
# "Renter" and those rows resolve to NA. Left ungated, a zero contract rent would read as
# the most affordable unit in the file.

tenure_levels <- c("Owner", "Renter")

tenure_detail_levels <- c(
  "Owner with mortgage",
  "Owner without mortgage",
  "Renter",
  "Renter, no cash rent"
)

cb_levels <- c("Not cost-burdened", "Cost-burdened", "Severely cost-burdened")

# ADJINC and ADJHSG both arrive as character, but the pinned tidycensus scales them
# inconsistently: ADJINC comes back already divided ("1.015250") while ADJHSG stays a raw
# 7-digit integer ("1000000"). Rescale only values still in integer form, so this holds
# under either representation.
adj_factor <- function(x) {
  f <- as.numeric(x)
  if_else(f > 100, f / 1e6, f)
}

# The vacant-unit supplemental call in pums_collect.R requests neither ADJHSG nor ADJINC,
# so both are NA on a vacant row and RNTP cannot be put in 2024 dollars from the record
# itself. The survey year is recoverable without a re-pull: a 2020+ PUMS SERIALNO begins
# with its four-digit survey year, and each year maps to exactly one ADJHSG factor. The
# lookup is built from the occupied records in this same file, so it needs no external
# constant, and section 10 asserts it covers all five years.

hsg_by_year <- pums_hh_base |>
  filter(!is.na(ADJHSG)) |>
  distinct(survey_year = str_sub(SERIALNO, 1, 4), adj_hsg = adj_factor(ADJHSG)) |>
  arrange(survey_year)

stopifnot(
  nrow(hsg_by_year) == 5,
  !anyNA(hsg_by_year$adj_hsg)
)

hsg_lookup <- set_names(hsg_by_year$adj_hsg, hsg_by_year$survey_year)

message("
ADJHSG factor by survey year (recovered from SERIALNO for vacant rows):")
hsg_by_year |>
  as.data.frame() |>
  print(row.names = FALSE)

pums_hh <- pums_hh_base |>
  mutate(
    # Tenure: TEN 1-2 owned, 3 rented for cash, 4 occupied without payment of rent
    tenure = factor(
      recode_values(
        TEN,
        c("1", "2") ~ "Owner",
        c("3", "4") ~ "Renter",
        default = NA_character_
      ),
      levels = tenure_levels
    ),
    tenure_detail = factor(
      recode_values(
        TEN,
        "1" ~ "Owner with mortgage",
        "2" ~ "Owner without mortgage",
        "3" ~ "Renter",
        "4" ~ "Renter, no cash rent",
        default = NA_character_
      ),
      levels = tenure_detail_levels
    ),
    # Household size, top-coded at 8 to match the HUD family-size adjustment table. NP is
    # NA on a vacant row, so hh_size stays NA there.
    hh_size = pmin(NP, 8),
    # Bedroom count, both record types. BDSP is a housing-record field and the vacant
    # supplement now requests it, so it is populated on occupied and vacant rows alike.
    # A studio codes as 0, which is a real value, not a missing one.
    bedrooms = as.numeric(BDSP),
    survey_year = str_sub(SERIALNO, 1, 4),
    # Per-record factors to 2024 dollars (see adj_factor() above). ADJINC stays NA on a
    # vacant row, which has no income to adjust; ADJHSG falls back to the survey-year
    # lookup so the asking rent below can be stated in 2024 dollars.
    adj_inc = adj_factor(ADJINC),
    adj_hsg = coalesce(adj_factor(ADJHSG), unname(hsg_lookup[survey_year])),
    # Nominal (own survey year) dollars, kept for the cost-burden ratio
    hh_income_nominal = HINCP,
    housing_cost_nominal = if_else(tenure == "Renter", GRNTP, SMOCP),
    # 2024 dollars — what AMI banding and the affordability test read
    hh_income = round(hh_income_nominal * adj_inc),
    housing_cost = round(housing_cost_nominal * adj_hsg),
    # Asking rent, vacant-for-rent rows only. RNTP is the monthly contract rent asked, so
    # it excludes the utilities that GRNTP includes for an occupied renter. contract_rent
    # below is that same measure on the occupied side.
    asking_rent_nominal = if_else(record_type == "Vacant for rent", RNTP, NA_real_),
    asking_rent = round(asking_rent_nominal * adj_hsg),
    # Contract rent, occupied cash-renter rows only. Same RNTP field, same ADJHSG
    # treatment, and the same measure as asking_rent above — that is the point of it.
    # housing_cost keeps GRNTP for cost burden and for every other renter-cost figure in
    # the report; contract_rent exists so pums_gap.R can put demand and supply on one
    # rent basis without imputing a utility allowance.
    contract_rent_nominal = if_else(
      record_type == "Occupied household" & tenure_detail == "Renter",
      RNTP,
      NA_real_
    ),
    contract_rent = round(contract_rent_nominal * adj_hsg),
    # Cost burden ratio, from nominal dollars so the factors cancel. Undefined for zero or
    # negative income, and for renters paying no cash rent, whose housing cost is not a
    # share of income.
    cost_burden = if_else(
      hh_income_nominal > 0 & tenure_detail != "Renter, no cash rent",
      housing_cost_nominal / (hh_income_nominal / 12),
      NA_real_
    ),
    cb_label = factor(
      case_when(
        is.na(cost_burden) ~ NA_character_,
        cost_burden > 0.50 ~ "Severely cost-burdened",
        cost_burden > 0.30 ~ "Cost-burdened",
        TRUE ~ "Not cost-burdened"
      ),
      levels = cb_levels
    )
  )

## 7a. Imputed gross rent for vacant-for-rent units ----
# A vacant unit is priced on RNTP, the contract rent asked, so it carries no utility cost
# at all. An occupied renter is priced on GRNTP, which includes utilities. A rent ceiling
# set at 30% of an income limit is meant to cover rent plus utilities, so the ceiling is a
# gross-rent ceiling and the vacant side has to be put on the same basis before it can be
# compared against it. HUD faces the same problem in reverse for its LIHTC and HOME rent
# limits and resolves it by subtracting a utility allowance from the ceiling to give a
# maximum contract rent; adding the allowance to the asking rent is the same correction
# applied on the other side of the comparison.
#
# The differential is measured from this file rather than taken from a published utility
# allowance schedule, so it reflects the 2020-2024 Richmond rental stock and needs no
# external source. It touches only the 231 vacant rows; every occupied row keeps the real
# GRNTP it reported.
#
# Four choices behind it, all recorded in METHODOLOGY.md:
#
#  - SURVEY-WEIGHTED, not unweighted. The differential describes the rental stock, and
#    WGTP is what turns a sample of records into the stock. The two readings diverge most
#    on studios, $82 weighted against $70 unweighted.
#  - MEDIAN, not mean. The mean runs above the 75th percentile in every bedroom cell, so a
#    thin tail of very high utility costs is pulling it. HUD's own allowances are typical
#    costs for a unit of that size, which is a median concept.
#  - FIVE-PLUS BEDROOMS SHARE ONE CELL. The 6-bedroom cell reads $158 on 10 records and
#    sits below the 5-bedroom $330, breaking a differential that rises with unit size in
#    every other cell. Collapsed, 5-or-more holds 49 records and reads $330, and the
#    series is monotonic without smoothing anything. 12 records in the whole rental
#    universe have 6 bedrooms, so this changes no published figure.
#  - REGION-WIDE, not by locality. Checked rather than assumed. Across all bedroom counts
#    the three localities read $136 (Richmond city), $163 (Henrico), and $170
#    (Chesterfield) — a $34 spread, narrower than the interquartile range inside any
#    single bedroom cell. The cells that would carry a locality-level differential are too
#    thin to support one: 4 bedrooms falls to 84-111 records per locality, 5 bedrooms to
#    6-15, and 6 bedrooms to 1-5, where the readings run $0, $158, and $521.

# Weighted median: the smallest observed value whose cumulative weight reaches half the
# total. No interpolation between adjacent values, which is the standard convention and
# keeps the result an observed dollar figure.
wtd_median <- function(x, w) {
  keep <- !is.na(x) & !is.na(w) & w > 0
  x <- x[keep]
  w <- w[keep]
  o <- order(x)
  x[o][which(cumsum(w[o]) / sum(w) >= 0.5)[1]]
}

util_diff <- pums_hh |>
  filter(record_type == "Occupied household", tenure_detail == "Renter") |>
  mutate(util_key = pmin(bedrooms, 5)) |>
  summarise(
    records = n(),
    util_diff = wtd_median(housing_cost - contract_rent, WGTP),
    .by = util_key
  ) |>
  arrange(util_key)

stopifnot(
  # One cell per bedroom key, 0 through 5, every one populated and positive
  nrow(util_diff) == 6,
  setequal(util_diff$util_key, 0:5),
  !anyNA(util_diff$util_diff),
  all(util_diff$util_diff > 0),
  # Rising with unit size, which is what the 5-plus collapse is there to guarantee
  all(diff(util_diff$util_diff) > 0),
  # Enough records behind every cell to support a median
  all(util_diff$records >= 30)
)

message("\nUtility differential by bedroom count (survey-weighted median of gross minus
contract rent, occupied cash renters, 2024 dollars; 5 means 5 or more):")
util_diff |>
  as.data.frame() |>
  print(row.names = FALSE)

pums_hh <- pums_hh |>
  mutate(util_key = pmin(bedrooms, 5)) |>
  left_join(util_diff |> select(util_key, util_diff), by = join_by(util_key)) |>
  mutate(
    # Vacant-for-rent rows only. asking_rent stays as it is — contract rent asked — and
    # this column is the same unit on a gross-rent basis. NA on every occupied row, which
    # has a real GRNTP in housing_cost and needs no imputation.
    asking_rent_gross = if_else(
      record_type == "Vacant for rent",
      round(asking_rent + util_diff),
      NA_real_
    )
  ) |>
  select(-util_key, -util_diff)

## 8. Householder race and ethnicity ----
# The six report groups and their display order come from r/acs_tenure_race.R, so a PUMS
# figure and an ACS figure carry the same axis. The collapse rule matches too: White
# alone gives way to White non-Hispanic, and American Indian or Alaska Native, Native
# Hawaiian or Pacific Islander, and some other race combine into "Another race" because
# each is too small to report on its own.
#
# One definitional difference from acs_tenure_race_group.rds, which data-notes.qmd
# carries: the nine B25003 letter tables overlap, so a Hispanic Black householder counts
# in both "Black" and "Hispanic or Latino" there. A PUMS household is a single row and
# cannot hold an overlapping classification, so HHLDRHISP takes precedence here and the
# five race groups are all non-Hispanic. PUMS group shares therefore sum to 100%, and
# the ACS ones do not. HHLDRHISP "01" is the not-Hispanic code.
#
# HHLDRHISP and HHLDRRAC1P are both NA on a vacant-for-rent row, so race_group is NA
# there. A vacant unit has no householder to classify.

group_levels <- c(
  "White, non-Hispanic",
  "Black",
  "Hispanic or Latino",
  "Asian",
  "Multiracial",
  "Another race"
)

pums_hh <- pums_hh |>
  mutate(
    race_group = factor(
      if_else(
        HHLDRHISP != "01",
        "Hispanic or Latino",
        recode_values(
          HHLDRRAC1P,
          "1" ~ "White, non-Hispanic",
          "2" ~ "Black",
          "6" ~ "Asian",
          "9" ~ "Multiracial",
          c("3", "4", "5", "7", "8") ~ "Another race",
          default = NA_character_
        )
      ),
      levels = group_levels
    )
  )

## 9. Write output ----

write_rds(pums_hh, "data/pums_hh.rds")
message("Wrote data/pums_hh.rds")

## 10. Validate ----

d <- read_rds("data/pums_hh.rds")

# The two record types get separate checks. Splitting the frame first keeps every
# household-level assertion as strict as it was before vacant units entered the file — an
# occupied household still must have a tenure, a size in range, and a race group.
occ <- d |> filter(record_type == "Occupied household")
vac <- d |> filter(record_type == "Vacant for rent")

stopifnot(
  # Structure shared by both record types
  nrow(d) > 0,
  nrow(occ) > 0,
  nrow(vac) > 0,
  # One row per housing unit
  !any(duplicated(d$SERIALNO)),
  !anyNA(d$record_type),
  nrow(occ) + nrow(vac) == nrow(d),
  # Replicate weights joined for every housing unit, vacant rows included
  sum(str_detect(names(d), "^WGTP[0-9]+$")) == 80,
  !anyNA(d$WGTP),
  !anyNA(d$WGTP1),
  !anyNA(d$WGTP80),
  # Geography columns behave: core-3 rows are labeled, mixed outer PUMAs are not
  all(!is.na(d$locality[d$core3])),
  all(is.na(d$locality[!d$core3])),
  setequal(unique(d$locality[d$core3]), unname(puma_locality)),
  # Housing-cost adjustment applied to every row, vacant included, spanning five years
  !anyNA(d$adj_hsg),
  all(between(d$adj_hsg, 0.9, 1.5)),
  n_distinct(d$adj_hsg) == 5,
  setequal(unique(d$survey_year), c("2020", "2021", "2022", "2023", "2024"))
)

## 10a. Occupied households ----

stopifnot(
  all(occ$SPORDER == 1),
  # No group-quarters or vacant record leaked into the occupied universe
  !any(occ$TEN == "b"),
  all(is.na(occ$VACS)),
  all(is.na(occ$vacancy_status)),
  # Every household has a tenure and a household size in range
  !anyNA(occ$tenure),
  !anyNA(occ$tenure_detail),
  all(between(occ$hh_size, 1, 8)),
  !anyNA(occ$hh_earners),
  # Dollar adjustment applied for every household, spanning more than one survey year
  !anyNA(occ$adj_inc),
  n_distinct(occ$adj_inc) > 1,
  all(between(occ$adj_inc, 0.9, 1.5)),
  # Every household lands in exactly one of the six report groups
  !anyNA(occ$race_group),
  setequal(levels(d$race_group), group_levels),
  # No asking rent on an occupied unit — those columns belong to the supply side
  all(is.na(occ$asking_rent)),
  all(is.na(occ$asking_rent_gross)),
  # Bedroom count present on every occupied unit, studios included
  !anyNA(occ$bedrooms),
  all(occ$bedrooms >= 0),
  # Contract rent populated for cash renters and absent everywhere else
  !anyNA(occ$contract_rent[occ$tenure_detail == "Renter"]),
  all(occ$contract_rent[occ$tenure_detail == "Renter"] > 0),
  all(is.na(occ$contract_rent[occ$tenure_detail != "Renter"])),
  # Contract rent never exceeds gross rent on the same row — utilities only add
  all(occ$contract_rent_nominal <= occ$housing_cost_nominal, na.rm = TRUE)
)

## 10b. Vacant-for-rent units ----
# The section 4 record-type test is asserted here: `!is.na(VACS)` and `is.na(SPORDER)`
# must pick out the same rows, so the split cannot silently misclassify a record.

stopifnot(
  # Every kept vacant row is a for-rent unit with an asking rent
  all(vac$TEN == "b"),
  all(vac$VACS == "1"),
  all(vac$vacancy_status == "For rent"),
  !anyNA(vac$asking_rent_nominal),
  !anyNA(vac$asking_rent),
  all(vac$asking_rent > 0),
  # Imputed gross rent present on every vacant row and strictly above the contract rent
  # asked, because the differential is positive in every bedroom cell
  !anyNA(vac$asking_rent_gross),
  all(vac$asking_rent_gross > vac$asking_rent),
  # No person record on a vacant unit, and the two identifying tests agree
  all(is.na(vac$SPORDER)),
  all(is.na(vac$PWGTP)),
  all(is.na(vac$NP)),
  all(is.na(vac$AGEP)),
  identical(is.na(d$SPORDER), !is.na(d$VACS)),
  # No household-level field is populated or zero-filled on a vacant unit
  all(is.na(vac$tenure)),
  all(is.na(vac$tenure_detail)),
  all(is.na(vac$hh_size)),
  all(is.na(vac$hh_income)),
  all(is.na(vac$hh_income_nominal)),
  all(is.na(vac$housing_cost)),
  all(is.na(vac$cost_burden)),
  all(is.na(vac$cb_label)),
  all(is.na(vac$race_group)),
  all(is.na(vac$hh_earners)),
  all(is.na(vac$adj_inc)),
  all(is.na(vac$contract_rent)),
  all(is.na(vac$contract_rent_nominal)),
  # Bedroom count present on every vacant unit — this is what the re-pull added
  !anyNA(vac$bedrooms),
  all(vac$bedrooms >= 0)
)

## 10c. Cost-burden cross-check against the Census-computed ratios ----
# GRPIP and OCPIP are integer percentages, top-coded at 101. Comparing only the
# un-top-coded rows, the derived ratio should match to within a rounding point.

cb_check <- d |>
  mutate(
    census_pct = if_else(tenure == "Renter", GRPIP, OCPIP),
    derived_pct = cost_burden * 100
  ) |>
  filter(!is.na(census_pct), census_pct < 101, !is.na(derived_pct)) |>
  mutate(gap = abs(derived_pct - census_pct))

message(
  "\nCost-burden cross-check on ", nrow(cb_check), " households — ",
  "max gap vs GRPIP/OCPIP: ", round(max(cb_check$gap), 2), " points; ",
  "share within 1 point: ", round(mean(cb_check$gap <= 1) * 100, 1), "%"
)

stopifnot(mean(cb_check$gap <= 1) > 0.99)

## 10d. Weighted household total against the published ACS table ----
# Same-vintage benchmark: B25003_001 for the three core-3 localities, 2020-2024 ACS.
# PUMS is a subsample of the same survey, so the totals should agree closely. A 3%
# tolerance covers the subsampling difference without letting a real error through.
#
# B25003's universe is occupied units, so the design is subset to occupied households
# before the benchmark. Leaving the vacant-for-rent rows in would add several thousand
# weighted units to a total the published table does not count.

survey_units <- d |>
  to_survey(type = "housing", design = "rep_weights")

survey_hh <- survey_units |>
  filter(record_type == "Occupied household")

survey_vac <- survey_units |>
  filter(record_type == "Vacant for rent")

acs_core3_hh <- read_rds("data/acs_tenure.rds") |>
  filter(
    table == "B25003",
    tenure == "Total",
    year == max(year),
    geoid %in% c("51041", "51087", "51760")
  ) |>
  pull(estimate) |>
  sum()

pums_core3_hh <- survey_hh |>
  filter(core3) |>
  summarise(households = survey_total(vartype = "se"))

message(
  "\nCore-3 households — PUMS: ",
  format(round(pums_core3_hh$households), big.mark = ","),
  " (SE ", format(round(pums_core3_hh$households_se), big.mark = ","), ") | ",
  "ACS B25003: ", format(acs_core3_hh, big.mark = ","), " | ",
  "difference: ",
  round((pums_core3_hh$households / acs_core3_hh - 1) * 100, 2), "%"
)

stopifnot(abs(pums_core3_hh$households / acs_core3_hh - 1) < 0.03)

## 10e. Composition diagnostics for the session log ----

message("\nHouseholds by tenure detail (weighted, core-3):")
survey_hh |>
  filter(core3) |>
  group_by(tenure_detail) |>
  summarise(households = survey_total(vartype = "cv")) |>
  # survey_total() reports the CV as a proportion; rescale to 0-100 so the printed
  # values read on the same scale as flag_reliability()'s 15/30 thresholds.
  mutate(
    households_cv = households_cv * 100,
    across(where(is.numeric), \(x) round(x, 1))
  ) |>
  as.data.frame() |>
  print(row.names = FALSE)

message("\nHouseholds by cost burden and tenure (weighted, core-3):")
survey_hh |>
  filter(core3, !is.na(cb_label)) |>
  group_by(tenure, cb_label) |>
  summarise(households = survey_total(vartype = "cv")) |>
  # survey_total() reports the CV as a proportion; rescale to 0-100 so the printed
  # values read on the same scale as flag_reliability()'s 15/30 thresholds.
  mutate(
    households_cv = households_cv * 100,
    across(where(is.numeric), \(x) round(x, 1))
  ) |>
  as.data.frame() |>
  print(row.names = FALSE)

message("\nHouseholds by householder race group (weighted, core-3):")
survey_hh |>
  filter(core3) |>
  group_by(race_group) |>
  summarise(households = survey_total(vartype = "cv")) |>
  # survey_total() reports the CV as a proportion; rescale to 0-100 so the printed
  # values read on the same scale as flag_reliability()'s 15/30 thresholds.
  mutate(
    households_cv = households_cv * 100,
    across(where(is.numeric), \(x) round(x, 1))
  ) |>
  as.data.frame() |>
  print(row.names = FALSE)

message("\nHousehold earner count distribution (unweighted records):")
occ |>
  count(hh_earners, name = "records") |>
  as.data.frame() |>
  print(row.names = FALSE)

message("\nMissing cost_burden (zero/negative income or no cash rent): ", sum(is.na(occ$cost_burden)))

# The inflation adjustment, so the log records how much it moved incomes.
message("\nADJINC factors present (one per survey year):")
occ |>
  count(adj_inc, name = "households") |>
  arrange(adj_inc) |>
  as.data.frame() |>
  print(row.names = FALSE)

message(
  "\nMedian household income — nominal: $",
  format(median(occ$hh_income_nominal[occ$hh_income_nominal > 0]), big.mark = ","),
  " | 2024 dollars: $",
  format(median(occ$hh_income[occ$hh_income_nominal > 0]), big.mark = ","),
  " | lift: ",
  round(
    (median(occ$hh_income[occ$hh_income_nominal > 0]) /
      median(occ$hh_income_nominal[occ$hh_income_nominal > 0]) - 1) * 100,
    1
  ),
  "%"
)

## 10f. Vacant-for-rent supply diagnostics ----
# The supply side pums_gap.R reads. Asking rent is contract rent in 2024 dollars, so it is
# not directly comparable to an occupied renter's gross rent; asking_rent_gross adds the
# section 7a differential and is the column pums_gap.R prices supply on.

message("\nVacant-for-rent units (weighted, core-3):")
survey_vac |>
  filter(core3) |>
  summarise(units = survey_total(vartype = "cv")) |>
  mutate(
    units_cv = units_cv * 100,
    across(where(is.numeric), \(x) round(x, 1))
  ) |>
  as.data.frame() |>
  print(row.names = FALSE)

message("\nVacant-for-rent units by locality (weighted, core-3):")
survey_vac |>
  filter(core3) |>
  group_by(locality) |>
  summarise(units = survey_total(vartype = "cv")) |>
  mutate(
    units_cv = units_cv * 100,
    across(where(is.numeric), \(x) round(x, 1))
  ) |>
  as.data.frame() |>
  print(row.names = FALSE)

message(
  "\nAsking rent, unweighted records — nominal median: $",
  format(median(vac$asking_rent_nominal), big.mark = ","),
  " | 2024 dollars: $", format(median(vac$asking_rent), big.mark = ","),
  " | range: $", format(min(vac$asking_rent), big.mark = ","),
  " to $", format(max(vac$asking_rent), big.mark = ",")
)

message(
  "Imputed gross asking rent, unweighted records — median: $",
  format(median(vac$asking_rent_gross), big.mark = ","),
  " | median differential applied: $",
  format(median(vac$asking_rent_gross - vac$asking_rent), big.mark = ","),
  " | range: $", format(min(vac$asking_rent_gross), big.mark = ","),
  " to $", format(max(vac$asking_rent_gross), big.mark = ",")
)

message("\nBedrooms by record type (unweighted records):")
d |>
  count(record_type, bedrooms, name = "records") |>
  pivot_wider(names_from = record_type, values_from = records, values_fill = 0) |>
  arrange(bedrooms) |>
  as.data.frame() |>
  print(row.names = FALSE)

# The median gap between the two occupied-side rent measures, which is what section 7a's
# bedroom-level differential decomposes and applies to the vacant side.
cash_rent <- occ |> filter(tenure_detail == "Renter")
message(
  "\nOccupied cash renters (", nrow(cash_rent), " records) — median contract rent: $",
  format(median(cash_rent$contract_rent), big.mark = ","),
  " | median gross rent: $", format(median(cash_rent$housing_cost), big.mark = ","),
  " | median gross-minus-contract: $",
  format(median(cash_rent$housing_cost - cash_rent$contract_rent), big.mark = ",")
)

message("\nVacant-for-rent records by survey year:")
vac |>
  count(survey_year, name = "records") |>
  as.data.frame() |>
  print(row.names = FALSE)

message("\npums_prep.R validation passed.")
