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
#  1. RENT THRESHOLD BASIS — a fixed 3-person income limit. The threshold at a band is
#     30% of that band's 3-person HUD FY2026 limit, divided by 12. Neither alternative is
#     available on both sides of the ratio: BDSP is NA on all 231 vacant rows, so HUD's
#     bedroom-based generic size cannot be applied to the supply side, and a vacant unit
#     has no occupant whose actual size could set the limit. A fixed size is the only rule
#     that prices a rent identically wherever it appears.
#
#  2. RENT MEASURE — contract rent on the vacant side, gross rent on the occupied side,
#     used as they arrive and caveated. asking_rent comes from RNTP and excludes the
#     utilities that GRNTP includes, so the vacant side's affordability is overstated.
#     RNTP is NA on all 21,066 occupied rows, so no utility differential can be computed
#     from this file. Vacant units are a small share of the rental stock (section 9 logs
#     it), which bounds the bias.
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
  "asking_rent" %in% names(pums_hh),
  n_distinct(hud_ami$hud_area) == 1
)

ami_levels <- levels(pums_ami$ami_band)
stopifnot(length(ami_levels) == 6, !anyNA(ami_levels))

region_label <- "Richmond region (core-3 PUMAs)"
locality_levels <- c(region_label, unique(unname(puma_locality)))

## 2. Rent-affordability thresholds ----
# Decision 1: a fixed 3-person limit sets every threshold. 30% of the annual limit,
# divided by 12, is the monthly rent a household at that limit can afford.

threshold_pct <- c(30, 50, 80, 100, 120)

thresholds <- hud_ami |>
  filter(household_size == 3, pct_ami %in% threshold_pct) |>
  arrange(pct_ami) |>
  mutate(max_rent = income_limit * 0.30 / 12)

stopifnot(
  nrow(thresholds) == length(threshold_pct),
  identical(thresholds$pct_ami, threshold_pct),
  all(diff(thresholds$max_rent) > 0)
)

# Named by AMI percentage, so an indicator expression below can read thr[["30"]].
thr <- set_names(thresholds$max_rent, as.character(thresholds$pct_ami))

message("Rent-affordability thresholds (30% of the 3-person HUD FY2026 limit):")
thresholds |>
  transmute(
    pct_ami,
    annual_limit_3person = income_limit,
    max_monthly_rent = round(max_rent)
  ) |>
  as.data.frame() |>
  print(row.names = FALSE)

## 3. Build the rental-unit universe ----
# One row per rental unit. Occupied renter households come from pums_ami.rds, which
# carries the ami_band the demand side reads (decision 6); vacant-for-rent units come from
# pums_hh.rds, which pums_ami.R filters out. No-cash-rent renters are dropped from both
# sides (decision 4). Owner-occupied units never enter — this is a rental gap.
#
# `rent` holds gross rent for an occupied unit and contract asking rent for a vacant one,
# both in 2024 dollars (decision 2). `band_rank` is the occupant household's AMI band as
# an integer 1-6, and is NA on a vacant row, which has no occupant to classify.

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
    rent = asking_rent,
    band_rank = NA_integer_
  )

# The two frames carry different column sets — pums_ami.rds adds ami_band and the joined
# limit_* thresholds — so bind_rows() fills the difference with NA. Only the columns named
# in this select() are used downstream, and each is present on both sides.
rental_units <- bind_rows(renter_hh, vacant_units)

stopifnot(
  nrow(rental_units) == nrow(renter_hh) + nrow(vacant_units),
  # A rent is required on every row: an occupied renter paying cash rent has a GRNTP, and
  # a vacant-for-rent unit has an RNTP. An NA here would silently fail every affordability
  # comparison below and undercount supply.
  !anyNA(rental_units$rent),
  all(!is.na(rental_units$band_rank[rental_units$is_renter_hh])),
  all(is.na(rental_units$band_rank[rental_units$is_vacant])),
  # is_renter_hh and is_vacant partition the frame
  all(xor(rental_units$is_renter_hh, rental_units$is_vacant))
)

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
# is at or below k; a unit is affordable when its rent is at or below that threshold's
# max_rent; a unit is available when it is affordable and is either vacant or occupied by
# a household at or below k.
#
# Discrete band k: the renter household must be in band k exactly, and the unit's rent
# must fall inside band k's own rent window — above band k-1's threshold and at or below
# band k's. The availability income test stays cumulative (vacant, or occupant at or below
# k), because that is the threshold in question at band k under the Joice definition.

# Rent window edges by band rank. Band 1's window is open at the bottom, and band 6 sits
# above the 120% threshold with no upper bound.
band_lower <- c(-Inf, thr[["30"]], thr[["50"]], thr[["80"]], thr[["100"]], thr[["120"]])
band_upper <- c(thr[["30"]], thr[["50"]], thr[["80"]], thr[["100"]], thr[["120"]], Inf)

# One helper per basis returns the five or six indicator expressions for a measure, so the
# 70 columns are declared once each rather than typed out. imap() over the code vector
# keeps the name and the index together (purrr 1.2.2 idiom).
cum_codes <- set_names(seq_along(threshold_pct), paste0("c", seq_along(threshold_pct)))
disc_codes <- set_names(seq_along(ami_levels), paste0("d", seq_along(ami_levels)))

cum_exprs <- cum_codes |>
  imap(\(k, code) {
    max_rent <- thr[[as.character(threshold_pct[k])]]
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
    lo <- band_lower[k]
    hi <- band_upper[k]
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
