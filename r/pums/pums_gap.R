# pums_gap.R ----
# What:   Computes the NLIHC-style affordable-and-available rental gap by AMI band, and
#         the renter-competition table behind it, from cached PUMS records. For each AMI
#         threshold it counts renter households, rental units affordable at that
#         threshold, and the subset of those units that are also available — then reports
#         the shortage as the difference.
# Source: data/pums_ami.rds (r/pums/pums_ami.R), data/pums_hh.rds (r/pums/pums_prep.R),
#         data/hud_ami.rds (r/hud_ami.R), data/acs_tenure.rds, data/baseline_2022.rds.
#         Cached .rds only — no API call, so this is a short run.
# Method: Joice, "Measuring Housing Affordability," Cityscape 16:1 (2014), Exhibits 6-7,
#         the same definition r/chas.R's shortage_homes_available already implements. A
#         unit is AFFORDABLE at a threshold when its rent is at or below 30% of that
#         threshold's monthly income limit. It is AVAILABLE when it is affordable AND is
#         either vacant-for-rent or occupied by a renter household at or below that same
#         threshold. Shortage is renter households minus available units, so a positive
#         figure means a deficit — the same sign convention as chas_gap.
# Output: data/pums_gap.rds            (+ data-out/pums_gap.csv)
#           geography x basis x band x measure, long/tidy, with se and a 0-100 cv
#         data/pums_gap_occupancy.rds  (+ data-out/pums_gap_occupancy.csv)
#           who occupies the affordable stock at each threshold: vacant, occupied by a
#           household at or below the threshold, occupied by a household above it
#
# Method decisions settled with Jonathan on 2026-09-09, recorded in METHODOLOGY.md:
#
#  1. RENT THRESHOLD BASIS — OVERRIDDEN 2026-09-09 (second session). Was a fixed 3-person
#     income limit, on the grounds that BDSP was NA on all 231 vacant rows. pums_collect.R
#     now requests BDSP in the vacant supplement, so it is populated on both record types
#     and the fixed-size workaround is retired. The threshold is now bedroom-based, using
#     HUD's generic occupancy standard of 1.5 persons per bedroom with a studio at 1
#     person (Joice, "Measuring Housing Affordability," Cityscape 16:1, 2014; the same
#     rule HUD applies to its own LIHTC and HOME rent limits). Section 2 builds it.
#
#     Why this matters: the fixed 3-person rule priced every unit in the file off one
#     limit, so the 80% AMI ceiling sat at $2,044 and 83% of the rental stock cleared it.
#     The cumulative shortage collapsed to 858 units at a CV of 105.3 and went negative
#     above that. A bedroom-based ceiling prices a studio and a 4-bedroom against
#     different limits, which is what the measure is supposed to do.
#
#  2. RENT MEASURE — CURRENT VERSION IS THE THIRD, dated 2026-09-09. Both sides are gross
#     rent. The occupied side is housing_cost (GRNTP), the real gross rent each renter
#     reported. The vacant side is asking_rent_gross, which pums_prep.R section 7a builds
#     by adding a bedroom-level utility differential to the RNTP asked. The differential
#     is the survey-weighted median of gross minus contract rent among occupied cash
#     renters, by bedroom count, with 5 or more bedrooms sharing one cell: $82 / $96 /
#     $156 / $237 / $324 / $330 for 0 through 5-plus bedrooms, all in 2024 dollars.
#
#     Why gross rent on both sides. The ceiling is 30% of an income limit, and 30% of
#     income is meant to cover rent plus utilities, so the ceiling is a gross-rent
#     ceiling. HUD makes the same correction in the opposite direction for its LIHTC and
#     HOME rent limits, subtracting a utility allowance from the ceiling to give a maximum
#     contract rent. Adding the allowance to the asking rent puts the correction on the
#     supply side instead, which leaves the ceilings untouched and leaves every occupied
#     record's real GRNTP in place. Gross rent is also the basis NLIHC, CHAS, and HUD
#     publish on, so chas_gap and this frame are comparable again.
#
#     Superseded versions, in order. (i) The first run compared contract rent on the
#     vacant side against gross rent on the occupied side, because RNTP was absent from
#     the main pull — a measure mismatch worth about $155 a month at the median. (ii) The
#     second version put both sides on contract rent after pums_collect.R added RNTP to
#     the main call. That fixed the mismatch between the two sides and left a new one
#     against the ceiling, which prices utilities the contract rents no longer carried.
#
#     Only the gap's affordability test is affected. housing_cost (GRNTP) already carried
#     every cost-burden figure in the report, and contract_rent and asking_rent stay in
#     pums_hh.rds untouched.
#
#  3. BAND SET — both readings published in one frame. `basis == "Cumulative"` carries the
#     five at-or-below thresholds (30/50/80/100/120% AMI), which is the NLIHC headline and
#     what the 2022 baseline's 30% and 80% figures measure. `basis == "Discrete"` carries
#     the six pums_ami.R bands for the renter-competition table.
#
#  4. NO-CASH-RENT RENTERS — out of both sides. Their GRNTP is NA, so the unit cannot be
#     priced into any band, and counting the household as demand with no priceable unit
#     would inflate the gap. Section 9 reports the excluded weighted total on its own, the
#     way r/chas.R reports renters_income_not_computed.
#
#  5. GEOGRAPHY — pooled core-3 plus the three localities, matching pums_ami.R. Hanover
#     and the secondary counties never get a PUMS estimate (METHODOLOGY.md).
#
#  6. DEMAND-SIDE BAND — read straight from pums_ami.rds, which bands each household on
#     its own actual-size income limit. The asymmetry against decision 1 is deliberate and
#     mirrors CHAS, where Table 8's income bands use actual household size while the RHUD
#     rent tiers use a generic size.
#
# Note:   Every estimate carries a replicate standard error and a 0-100 `cv`. Nothing is
#         suppressed here — tiering with flag_reliability() and cell suppression happen in
#         the chapter, matching how pums_ami.R hands off.

## 1. Setup ----

library(tidyverse)
library(tidycensus) # to_survey()
library(srvyr)
source("_common.R") # puma_locality; export_csv()

pums_ami <- read_rds("data/pums_ami.rds")
pums_hh <- read_rds("data/pums_hh.rds")
hud_ami <- read_rds("data/hud_ami.rds")

stopifnot(
  all(pums_ami$record_type == "Occupied household"),
  "asking_rent_gross" %in% names(pums_hh),
  "bedrooms" %in% names(pums_hh),
  "bedrooms" %in% names(pums_ami),
  "housing_cost" %in% names(pums_ami),
  n_distinct(hud_ami$hud_area) == 1
)

ami_levels <- levels(pums_ami$ami_band)
stopifnot(length(ami_levels) == 6, !anyNA(ami_levels))

region_label <- "Richmond region (core-3 PUMAs)"
locality_levels <- c(region_label, unique(unname(puma_locality)))

## 2. Rent-affordability ceilings by bedroom count ----
# Decision 1 as revised: HUD's bedroom-based generic household size. A unit is priced
# against the income limit for the household HUD assumes would occupy it, not against one
# fixed size. The occupancy standard is 1.5 persons per bedroom with a studio at 1 person
# — HUD's own rule for its LIHTC and HOME rent limits, and the RHUD convention behind
# Joice (2014). A studio gets 1 person, a 1-bedroom 1.5, a 2-bedroom 3, a 3-bedroom 4.5,
# a 4-bedroom 6, then the cap at 8, the largest size HUD publishes.
#
# Half-person sizes are not an artifact to round away. HUD prices a 1-bedroom at the
# midpoint of its 1-person and 2-person limits, and approx() below reproduces that linear
# interpolation exactly. Rounding would move a 1-bedroom ceiling by a full family-size
# step in whichever direction the rounding rule happened to go.
#
# The grid runs to 12 bedrooms so no observed BDSP can fall off the end. Six bedrooms and
# above all collapse onto the 8-person cap, which is intended.

threshold_pct <- c(30, 50, 80, 100, 120)

generic_hh_size <- function(bedrooms) pmin(pmax(1.5 * bedrooms, 1), 8)

# Linear interpolation between the whole-person HUD limits, matching HUD's own treatment
# of a half-person generic size. rule = 2 clamps outside 1-8, which generic_hh_size()
# already guarantees against.
size_limit <- function(pct, size) {
  lim <- hud_ami |>
    filter(pct_ami == pct) |>
    arrange(household_size)
  approx(lim$household_size, lim$income_limit, xout = size, rule = 2)$y
}

rent_limits <- expand_grid(bed_key = 0:12, pct_ami = threshold_pct) |>
  mutate(
    generic_size = generic_hh_size(bed_key),
    income_limit = map2_dbl(pct_ami, generic_size, size_limit),
    max_rent = income_limit * 0.30 / 12
  )

stopifnot(
  !anyNA(rent_limits$max_rent),
  all(rent_limits$max_rent > 0)
)

# Wide, one column per cumulative threshold: mr1 is the 30% ceiling, mr5 the 120% one.
# The join key is named bed_key on both sides, so join_by() drops neither column
# (CLAUDE.md known gotcha).
rent_limits_wide <- rent_limits |>
  mutate(col = paste0("mr", match(pct_ami, threshold_pct))) |>
  select(bed_key, col, max_rent) |>
  pivot_wider(names_from = col, values_from = max_rent)

mr_cols <- paste0("mr", seq_along(threshold_pct))

stopifnot(
  nrow(rent_limits_wide) == 13,
  all(mr_cols %in% names(rent_limits_wide)),
  # Ceilings rise across AMI steps within every bedroom count. This is what makes the
  # discrete rent windows in section 4 tile the rent range exactly once per record.
  all(apply(as.matrix(rent_limits_wide[mr_cols]), 1, \(x) all(diff(x) > 0))),
  # And a larger unit never gets a lower ceiling at a given AMI step.
  all(apply(as.matrix(rent_limits_wide[mr_cols]), 2, \(x) all(diff(x) >= 0)))
)

message("Rent ceilings by bedroom count (30% of the HUD FY2026 limit, monthly):")
rent_limits |>
  filter(bed_key <= 6) |>
  select(bed_key, generic_size, pct_ami, max_rent) |>
  mutate(max_rent = round(max_rent)) |>
  pivot_wider(names_from = pct_ami, values_from = max_rent, names_prefix = "pct") |>
  as.data.frame() |>
  print(row.names = FALSE)

## 3. Build the rental-unit universe ----
# One row per rental unit. Occupied renter households come from pums_ami.rds, which
# carries the ami_band the demand side reads (decision 6); vacant-for-rent units come from
# pums_hh.rds, which pums_ami.R filters out. No-cash-rent renters are dropped from both
# sides (decision 4). Owner-occupied units never enter — this is a rental gap.
#
# `rent` is gross rent on both sides, in 2024 dollars (decision 2, third version):
# housing_cost (GRNTP, utilities included) for an occupied renter, asking_rent_gross for a
# vacant unit — the RNTP asked plus pums_prep.R section 7a's bedroom-level utility
# differential. contract_rent and asking_rent are deliberately not used here: the section
# 2 ceilings are 30% of an income limit and so are gross-rent ceilings.
#
# `band_rank` is the occupant household's AMI band as an integer 1-6, and is NA on a
# vacant row, which has no occupant to classify.

renter_hh <- pums_ami |>
  filter(tenure == "Renter", tenure_detail != "Renter, no cash rent") |>
  mutate(
    is_renter_hh = TRUE,
    is_vacant = FALSE,
    rent = housing_cost,
    band_rank = as.integer(ami_band)
  )

vacant_units <- pums_hh |>
  filter(record_type == "Vacant for rent") |>
  mutate(
    is_renter_hh = FALSE,
    is_vacant = TRUE,
    rent = asking_rent_gross,
    band_rank = NA_integer_
  )

# The two frames carry different column sets — pums_ami.rds adds ami_band and the joined
# limit_* thresholds — so bind_rows() fills the difference with NA. Only the columns named
# in this select() are used downstream, and each is present on both sides.
rental_units <- bind_rows(renter_hh, vacant_units)

# Each unit's own rent ceilings, from its bedroom count (section 2). An NA bedroom count
# falls back to bed_key 2, whose generic size is 3 persons — exactly the fixed-size rule
# this session superseded, so the fallback degrades to the old behavior for that record
# instead of dropping it. BDSP is populated on every record in the current file, so the
# fallback fires on nothing; the count is logged rather than asserted, because a future
# re-pull could legitimately introduce a missing value.
n_bed_missing <- sum(is.na(rental_units$bedrooms))
message(
  "Rental units with a missing bedroom count (3-person fallback applied): ",
  n_bed_missing
)

rental_units <- rental_units |>
  mutate(bed_key = pmin(coalesce(bedrooms, 2), 12)) |>
  left_join(rent_limits_wide, by = join_by(bed_key))

stopifnot(
  nrow(rental_units) == nrow(renter_hh) + nrow(vacant_units),
  # A rent is required on every row: an occupied renter paying cash rent has a GRNTP, and
  # a vacant-for-rent unit has an imputed gross rent. An NA here would silently fail every
  # affordability comparison below and undercount supply.
  !anyNA(rental_units$rent),
  all(!is.na(rental_units$band_rank[rental_units$is_renter_hh])),
  all(is.na(rental_units$band_rank[rental_units$is_vacant])),
  # is_renter_hh and is_vacant partition the frame
  all(xor(rental_units$is_renter_hh, rental_units$is_vacant)),
  # Every unit got its bedroom-based ceilings, and they rise across the five thresholds
  all(map_lgl(rental_units[mr_cols], \(x) !anyNA(x))),
  all(apply(as.matrix(rental_units[mr_cols]), 1, \(x) all(diff(x) > 0)))
)

message("\nRental units by bedroom count (unweighted records):")
rental_units |>
  count(is_vacant, bed_key, name = "records") |>
  mutate(side = if_else(is_vacant, "Vacant for rent", "Renter household")) |>
  select(side, bedrooms = bed_key, records) |>
  pivot_wider(names_from = side, values_from = records, values_fill = 0) |>
  arrange(bedrooms) |>
  as.data.frame() |>
  print(row.names = FALSE)

message(
  "\nRental-unit records: ", nrow(rental_units),
  " (renter households ", nrow(renter_hh),
  ", vacant for rent ", nrow(vacant_units), ")"
)

## 4. Affordability and availability indicators ----
# Every measure is a count of records, so each is a 0/1 variable whose survey total is the
# estimate. A shortage is a difference of two such counts, which is still a linear
# statistic on the same records, so survey_total() of the difference gives it a proper
# replicate standard error.
#
# Indicator names are `measure__basis__code`, joined by a double underscore so a later
# separate_wider_delim() can split them. `code` is c1-c5 for the cumulative thresholds and
# d1-d6 for the discrete bands; section 5 maps codes back to labels.
#
# Cumulative at threshold k (rank_max = k): a renter household counts when its band rank
# is at or below k; a unit is affordable when its rent is at or below its OWN mrk ceiling
# — the bedroom-based one attached in section 3, so the comparison is per record rather
# than against a single scalar; a unit is available when it is affordable and is either
# vacant or occupied by a household at or below k.
#
# Discrete band k: the renter household must be in band k exactly, and the unit's rent
# must fall inside band k's own rent window — above its mr(k-1) ceiling and at or below
# its mrk ceiling. Those edges are per record too, so a studio and a 4-bedroom renting at
# the same dollar figure can land in different bands, which is the point. Band 1's window
# is open at the bottom and band 6 sits above mr5 with no upper bound. The availability
# income test stays cumulative (vacant, or occupant at or below k), because that is the
# threshold in question at band k under the Joice definition.

# Window edges as column references, resolved per record when the expression evaluates.
band_lo_expr <- c(list(expr(-Inf)), map(mr_cols, sym))
band_hi_expr <- c(map(mr_cols, sym), list(expr(Inf)))

# One helper per basis returns the five or six indicator expressions for a measure, so the
# 70 columns are declared once each rather than typed out. imap() over the code vector
# keeps the name and the index together (purrr 1.2.2 idiom).
cum_codes <- set_names(seq_along(threshold_pct), paste0("c", seq_along(threshold_pct)))
disc_codes <- set_names(seq_along(ami_levels), paste0("d", seq_along(ami_levels)))

cum_exprs <- cum_codes |>
  imap(\(k, code) {
    max_rent <- sym(mr_cols[k])
    renters <- expr(as.numeric(is_renter_hh & band_rank <= !!k))
    afford <- expr(as.numeric(rent <= !!max_rent))
    avail <- expr(as.numeric(
      rent <= !!max_rent & (is_vacant | coalesce(band_rank <= !!k, FALSE))
    ))
    set_names(
      list(
        renters,
        afford,
        avail,
        expr(!!renters - !!avail),
        expr(!!renters - !!afford),
        expr(as.numeric(rent <= !!max_rent & is_vacant)),
        expr(as.numeric(
          rent <= !!max_rent & !is_vacant & band_rank <= !!k
        )),
        expr(as.numeric(
          rent <= !!max_rent & !is_vacant & band_rank > !!k
        ))
      ),
      paste0(
        c(
          "renters", "affordable", "available", "shortage",
          "shortage_affordable_only", "units_vacant",
          "units_occupied_at_or_below", "units_occupied_above"
        ),
        "__cum__", code
      )
    )
  }) |>
  list_flatten(name_spec = "{inner}")

disc_exprs <- disc_codes |>
  imap(\(k, code) {
    lo <- band_lo_expr[[k]]
    hi <- band_hi_expr[[k]]
    renters <- expr(as.numeric(is_renter_hh & band_rank == !!k))
    afford <- expr(as.numeric(rent > !!lo & rent <= !!hi))
    avail <- expr(as.numeric(
      rent > !!lo & rent <= !!hi & (is_vacant | coalesce(band_rank <= !!k, FALSE))
    ))
    set_names(
      list(renters, afford, avail, expr(!!renters - !!avail), expr(!!renters - !!afford)),
      paste0(
        c("renters", "affordable", "available", "shortage", "shortage_affordable_only"),
        "__disc__", code
      )
    )
  }) |>
  list_flatten(name_spec = "{inner}")

ind_exprs <- c(cum_exprs, disc_exprs)
ind_cols <- names(ind_exprs)

rental_units <- rental_units |> mutate(!!!ind_exprs)

stopifnot(
  # No indicator may be NA: an NA would propagate through survey_total() and blank out the
  # cell rather than counting a zero. coalesce() on the band_rank test in the availability
  # expressions is what guarantees this for the vacant rows.
  all(map_lgl(rental_units[ind_cols], \(x) !anyNA(x))),
  # A discrete band's rent windows tile the whole rent range exactly once, so the six
  # discrete affordable indicators must sum to 1 on every record.
  all(rowSums(rental_units[paste0("affordable__disc__", names(disc_codes))]) == 1),
  # An available unit is always a subset of an affordable one, at every threshold.
  all(map_lgl(names(cum_codes), \(code) {
    all(
      rental_units[[paste0("available__cum__", code)]] <=
        rental_units[[paste0("affordable__cum__", code)]]
    )
  }))
)

## 5. Survey design and estimation ----
# Core-3 subpopulation, filtered after to_survey() so the replicate variance is computed on
# the subpopulation rather than on a pre-subset design — same pattern as pums_ami.R.

design_core3 <- rental_units |>
  to_survey(type = "housing", design = "rep_weights") |>
  filter(core3)

# survey_total() across the indicator columns returns two columns per measure: the
# estimate and `_se`. estimate_long() reshapes that wide block into one row per geography
# x measure, then splits the encoded name back into its parts.
#
# Only the standard error is requested. srvyr's own `cv` vartype is se/estimate, which
# warns and returns a negative value on a shortage estimate that is a surplus; the CV is
# derived from the standard error in section 5 instead, as a magnitude.
estimate_long <- function(design) {
  design |>
    summarise(across(all_of(ind_cols), \(x) survey_total(x, vartype = "se"))) |>
    ungroup() |>
    pivot_longer(
      cols = matches("__(cum|disc)__"),
      names_to = "column",
      values_to = "value"
    ) |>
    mutate(
      stat = if_else(str_ends(column, "_se"), "se", "estimate"),
      key = str_remove(column, "_se$")
    ) |>
    select(-column) |>
    pivot_wider(names_from = stat, values_from = value) |>
    separate_wider_delim(key, "__", names = c("measure", "basis", "code"))
}

est_locality <- design_core3 |>
  group_by(locality) |>
  estimate_long()

est_region <- design_core3 |>
  estimate_long() |>
  mutate(locality = region_label)

cum_labels <- paste0("At or below ", threshold_pct, "% AMI")

band_lookup <- bind_rows(
  tibble(basis = "cum", code = names(cum_codes), band = cum_labels),
  tibble(basis = "disc", code = names(disc_codes), band = ami_levels)
)

basis_levels <- c("Cumulative", "Discrete")
band_levels <- c(cum_labels, ami_levels)

# The CV is a magnitude on a 0-100 scale, so it is built from the standard error over the
# absolute estimate — a shortage estimate can be negative where there is a surplus, and a
# signed CV would mislabel those cells under flag_reliability(). It is undefined on a zero
# estimate.
gap_all <- bind_rows(est_region, est_locality) |>
  left_join(band_lookup, by = join_by(basis, code)) |>
  mutate(
    locality = factor(locality, levels = locality_levels),
    basis = factor(
      if_else(basis == "cum", "Cumulative", "Discrete"),
      levels = basis_levels
    ),
    band = factor(band, levels = band_levels),
    cv = if_else(estimate == 0, NA_real_, se / abs(estimate) * 100)
  ) |>
  select(locality, basis, band, measure, estimate, se, cv) |>
  arrange(locality, basis, band, measure)

stopifnot(
  !anyNA(gap_all$band),
  !anyNA(gap_all$estimate),
  nrow(gap_all) == length(locality_levels) * (5 * 8 + 6 * 5)
)

## 6. Split the gap frame from the occupancy frame ----
# The gap frame is what a chapter plots: renter households, affordable units, available
# units, and the two shortage measures. The occupancy frame is the renter-competition
# story underneath it — who is living in the affordable stock at each threshold.

gap_measures <- c(
  "renters", "affordable", "available", "shortage", "shortage_affordable_only"
)
occ_measures <- c("units_vacant", "units_occupied_at_or_below", "units_occupied_above")

pums_gap <- gap_all |>
  filter(measure %in% gap_measures) |>
  mutate(measure = factor(measure, levels = gap_measures)) |>
  arrange(locality, basis, band, measure)

pums_gap_occupancy <- gap_all |>
  filter(measure %in% occ_measures) |>
  mutate(measure = factor(measure, levels = occ_measures)) |>
  # Share of the affordable stock each occupant group holds, so a figure can plot the
  # composition without recomputing the denominator.
  mutate(
    total = sum(estimate),
    share = if_else(total > 0, estimate / total, NA_real_),
    .by = c(locality, band)
  ) |>
  select(locality, band, measure, estimate, se, cv, total, share) |>
  arrange(locality, band, measure)

stopifnot(
  nrow(pums_gap) == length(locality_levels) * (5 * 5 + 6 * 5),
  nrow(pums_gap_occupancy) == length(locality_levels) * 5 * 3,
  # The occupancy frame covers the cumulative thresholds only, since a discrete rent
  # window has no single occupant income threshold to split on.
  all(pums_gap_occupancy$band %in% cum_labels)
)

## 7. Write output ----

write_rds(pums_gap, "data/pums_gap.rds")
export_csv(pums_gap, "pums_gap")
message(
  "\nWrote data/pums_gap.rds + data-out/pums_gap.csv (", nrow(pums_gap), " rows)"
)

write_rds(pums_gap_occupancy, "data/pums_gap_occupancy.rds")
export_csv(pums_gap_occupancy, "pums_gap_occupancy")
message(
  "Wrote data/pums_gap_occupancy.rds + data-out/pums_gap_occupancy.csv (",
  nrow(pums_gap_occupancy), " rows)"
)

## 8. Validate ----

g <- read_rds("data/pums_gap.rds")
o <- read_rds("data/pums_gap_occupancy.rds")

# Wide helper for the arithmetic identities below.
gw <- g |>
  select(locality, basis, band, measure, estimate) |>
  pivot_wider(names_from = measure, values_from = estimate)

# Occupancy counts joined to the cumulative gap counts they have to reconcile against.
# The join is on equal-named keys only (CLAUDE.md known gotcha), so both frames' columns
# survive it.
ow <- o |>
  select(locality, band, measure, estimate, total) |>
  pivot_wider(names_from = measure, values_from = estimate) |>
  left_join(
    gw |>
      filter(basis == "Cumulative") |>
      select(locality, band, affordable, available),
    by = join_by(locality, band)
  )

stopifnot(nrow(ow) == length(locality_levels) * length(cum_labels), !anyNA(ow$affordable))

stopifnot(
  # Structure
  nrow(g) > 0,
  nrow(o) > 0,
  n_distinct(g$locality) == 4,
  setequal(levels(g$basis), basis_levels),
  !anyNA(g$estimate),
  !anyNA(g$se),
  !anyNA(o$estimate),
  # Every geography carries every band x measure cell
  nrow(gw) == length(locality_levels) * (length(cum_labels) + length(ami_levels)),
  # Available units never exceed affordable units, and neither is negative
  all(gw$available <= gw$affordable + 1e-6),
  all(gw$affordable >= 0),
  all(gw$available >= 0),
  all(gw$renters >= 0),
  # The two shortage measures are the differences they claim to be
  all(abs(gw$shortage - (gw$renters - gw$available)) < 1e-6),
  all(abs(gw$shortage_affordable_only - (gw$renters - gw$affordable)) < 1e-6),
  # An availability-adjusted shortage is never smaller than the stock-count one, because
  # availability only ever removes units from the affordable count
  all(gw$shortage >= gw$shortage_affordable_only - 1e-6),
  # Occupancy split is exhaustive: vacant + at-or-below + above equals affordable stock,
  # and vacant + at-or-below equals the available count
  all(abs(ow$total - ow$affordable) < 1e-6),
  all(abs(
    ow$units_vacant + ow$units_occupied_at_or_below + ow$units_occupied_above -
      ow$affordable
  ) < 1e-6),
  all(abs(
    ow$units_vacant + ow$units_occupied_at_or_below - ow$available
  ) < 1e-6),
  # Shares sum to 1 within every geography-band column, where the stock is non-zero
  all(abs(tapply(o$share, list(o$locality, o$band), sum) - 1) < 1e-9, na.rm = TRUE),
  # Discrete renter counts sum to the whole in-scope renter universe, and the cumulative
  # count at 120% AMI can never exceed it
  all(
    gw |>
      filter(basis == "Discrete") |>
      summarise(total = sum(renters), .by = locality) |>
      pull(total) >
      gw |>
        filter(basis == "Cumulative", band == last(cum_labels)) |>
        arrange(locality) |>
        pull(renters) - 1e-6
  )
)

## 8a. Renter-household reconciliation ----
# Two ties back to the figure pums_ami.R already benchmarked against ACS B25003. First the
# all-household total on an independent design, which must reproduce 381,842. Then the
# renter universe: this script's in-scope renter count plus the excluded no-cash-rent
# households must equal the full renter total pums_ami.R published.

design_all_hh <- pums_ami |>
  to_survey(type = "housing", design = "rep_weights") |>
  filter(core3)

hh_totals <- design_all_hh |>
  summarise(
    all_households = survey_total(vartype = "se"),
    renters_all = survey_total(as.numeric(tenure == "Renter"), vartype = "se"),
    renters_no_cash = survey_total(
      as.numeric(tenure_detail == "Renter, no cash rent"),
      vartype = "se"
    )
  )

acs_core3_hh <- read_rds("data/acs_tenure.rds") |>
  filter(
    table == "B25003",
    tenure == "Total",
    year == max(year),
    geoid %in% c("51041", "51087", "51760")
  ) |>
  pull(estimate) |>
  sum()

message(
  "\nAll occupied households — PUMS: ",
  format(round(hh_totals$all_households), big.mark = ","),
  " (SE ", format(round(hh_totals$all_households_se), big.mark = ","), ")",
  " | ACS B25003: ", format(acs_core3_hh, big.mark = ","),
  " | difference: ",
  round((hh_totals$all_households / acs_core3_hh - 1) * 100, 2), "%"
)

stopifnot(abs(hh_totals$all_households / acs_core3_hh - 1) < 0.03)

renters_in_scope <- gw |>
  filter(locality == region_label, basis == "Discrete") |>
  pull(renters) |>
  sum()

message(
  "Renter households — pums_ami.R total: ",
  format(round(hh_totals$renters_all), big.mark = ","),
  " | no cash rent, excluded: ",
  format(round(hh_totals$renters_no_cash), big.mark = ","),
  " | in scope here: ", format(round(renters_in_scope), big.mark = ","),
  " | residual: ",
  round(hh_totals$renters_all - hh_totals$renters_no_cash - renters_in_scope, 1)
)

# The three must reconcile exactly: the in-scope renter universe is the full renter total
# less the no-cash-rent households, with nothing else dropped. A non-zero residual would
# mean a renter household lost its band or its rent somewhere in section 3.
stopifnot(
  abs(hh_totals$renters_all - hh_totals$renters_no_cash - renters_in_scope) < 1
)

## 9. Headline figures for the session log ----

vacant_supply <- design_core3 |>
  summarise(units = survey_total(as.numeric(is_vacant), vartype = c("se", "cv")))

rental_supply <- design_core3 |>
  summarise(units = survey_total(vartype = c("se", "cv")))

message(
  "\nRental stock in scope: ", format(round(rental_supply$units), big.mark = ","),
  " units (CV ", round(rental_supply$units_cv * 100, 1), ")",
  " | vacant for rent: ", format(round(vacant_supply$units), big.mark = ","),
  " (", scales::percent(vacant_supply$units / rental_supply$units, accuracy = 0.1),
  " of stock, CV ", round(vacant_supply$units_cv * 100, 1), ")"
)

message("\nMedian gross rent, unweighted records — renter households: $",
  format(median(renter_hh$rent), big.mark = ","),
  " | vacant for rent, imputed: $", format(median(vacant_units$rent), big.mark = ",")
)

message("\n-- Cumulative affordable-and-available gap, region --")
g |>
  filter(locality == region_label, basis == "Cumulative") |>
  select(band, measure, estimate, cv) |>
  pivot_wider(names_from = measure, values_from = c(estimate, cv)) |>
  mutate(
    out = paste0(
      band, ": ", scales::comma(round(estimate_renters)), " renter households, ",
      scales::comma(round(estimate_affordable)), " affordable, ",
      scales::comma(round(estimate_available)), " affordable and available",
      " -> shortage ", scales::comma(round(estimate_shortage)),
      " (CV ", round(cv_shortage, 1), ")"
    )
  ) |>
  pull(out) |>
  walk(message)

message("\n-- Discrete band detail, region --")
g |>
  filter(locality == region_label, basis == "Discrete") |>
  select(band, measure, estimate, cv) |>
  pivot_wider(names_from = measure, values_from = c(estimate, cv)) |>
  mutate(
    out = paste0(
      band, ": ", scales::comma(round(estimate_renters)), " renter households, ",
      scales::comma(round(estimate_affordable)), " affordable, ",
      scales::comma(round(estimate_available)), " affordable and available",
      " -> shortage ", scales::comma(round(estimate_shortage)),
      " (CV ", round(cv_shortage, 1), ")"
    )
  ) |>
  pull(out) |>
  walk(message)

message("\n-- Cumulative shortage by locality --")
g |>
  filter(locality != region_label, basis == "Cumulative", measure == "shortage") |>
  mutate(
    out = paste0(
      locality, " | ", band, ": ", scales::comma(round(estimate)),
      " (CV ", round(cv, 1), ")"
    )
  ) |>
  pull(out) |>
  walk(message)

message("\n-- Who occupies the affordable stock, region --")
o |>
  filter(locality == region_label) |>
  mutate(
    out = paste0(
      band, " | ", measure, ": ", scales::comma(round(estimate)),
      " (", scales::percent(share, accuracy = 0.1), ", CV ", round(cv, 1), ")"
    )
  ) |>
  pull(out) |>
  walk(message)

message(
  "\nCells above CV-30 — gap frame: ", sum(g$cv > 30, na.rm = TRUE), " of ", nrow(g),
  " | occupancy frame: ", sum(o$cv > 30, na.rm = TRUE), " of ", nrow(o)
)

## 9a. 2022 baseline comparison — logged, never gated ----
# The 2022 Framework's figures are transcribed from the rendered rrh-framework site
# (METHODOLOGY.md, Baselines). Three reasons this is a narrative comparison and not a
# gate, beyond the standing 2020-2024 vs 2016-2020 vintage difference: the 2022 "region"
# is the 4 primary localities while this figure is core-3, the 2022 gap came from a
# different method, and the 2022 source's own 80% AMI figure is internally inconsistent
# (both 2015 and 2019 are given as 38,778 despite a stated +1,220 increase).

baseline <- read_rds("data/baseline_2022.rds")

current_30 <- gw |>
  filter(locality == region_label, basis == "Cumulative", band == cum_labels[1]) |>
  pull(shortage)

current_80 <- gw |>
  filter(locality == region_label, basis == "Cumulative", band == cum_labels[3]) |>
  pull(shortage)

pct_change <- function(current, base) {
  paste0(
    format(round(current), big.mark = ","), " vs ", format(base, big.mark = ","),
    " (", if_else(current >= base, "+", ""),
    round((current / base - 1) * 100, 1), "%)"
  )
}

base_30 <- baseline |>
  filter(metric == "rental_gap_30ami", geography == "region") |>
  pull(value) |>
  first()

base_80 <- baseline |>
  filter(metric == "rental_gap_80ami", geography == "region") |>
  pull(value) |>
  first()

message("\n-- 2022 baseline comparison (logged, not gated) --")
message("Gap at or below 30% AMI: ", pct_change(current_30, base_30))
message("Gap at or below 80% AMI: ", pct_change(current_80, base_80))

message(
  "\n2022 scope caveats: the baseline 'region' is the 4 primary localities, this figure ",
  "is core-3; the methods differ; the 2022 80% AMI figure is internally inconsistent in ",
  "its own source."
)

message("\npums_gap.R validation passed.")
