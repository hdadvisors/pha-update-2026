# pums_gap_sheet.R ----
# What:   Assembles the at-or-below-50%-AMI rental gap decomposition behind the print fact
#         sheets for the three PUMS-covered localities (Chesterfield, Henrico, Richmond
#         city), plus a core-3 total. One row per locality, one column per fact-sheet
#         component, so gaps.qmd and the local pages read the same numbers the sheets print.
# Source: data/pums_gap.rds, data/pums_gap_occupancy.rds (r/pums/pums_gap.R),
#         data/pums_ami_bands.rds, data/pums_ami.rds (r/pums/pums_ami.R). Cached .rds only;
#         no API call.
# Method: The sheet's figures are recombinations of existing outputs, not a new estimate.
#           need                 = renter households at or below 50% AMI   (pums_gap)
#           affordable           = rental units affordable at 50% AMI      (pums_gap)
#           occupied_below       = affordable-and-available units          (pums_gap)
#           occupied_higher      = affordable units held by higher incomes (pums_gap_occupancy)
#           not_built            = need - affordable
#           pay_affordable       = renters at or below 50% AMI who are not cost-burdened,
#                                  less renters with no cash rent         (pums_ami_bands)
#           gap                  = need - pay_affordable
#           burdened_mismatch    = occupied_below - pay_affordable
#           burdened_shortage    = gap - burdened_mismatch  (= need - occupied_below)
#           zero_income          = cash renters in pay_affordable whose income is zero or
#                                  negative, so no cost burden is computable (pums_ami);
#                                  a subset for the chart note, not a separate component
#         Supply components (occupied_below + occupied_higher + not_built) sum to need.
#         pums_ami_bands folds no-cash-rent renters into "not burdened" and counts them in
#         its renter total; pums_gap excludes them from both sides. The difference
#         (bands_renters - need) is removed from pay_affordable so both frames tie.
#         The core-3 row is the sum of the three localities.
# Output: data/pums_gap_sheet.rds  (+ data-out/pums_gap_sheet.csv)

## 1. Setup ----
library(tidyverse)
source("_common.R") # export_csv()

stopifnot(file.exists(
  "data/pums_gap.rds", "data/pums_gap_occupancy.rds", "data/pums_ami_bands.rds",
  "data/pums_ami.rds"
))

reg <- "Richmond region (core-3 PUMAs)"
locs <- c("Richmond city", "Henrico County", "Chesterfield County")
thr <- "At or below 50% AMI"
low_bands <- c("Below 30% AMI", "30-50% AMI")

## 2. Gap frame components ----
pums_gap <- read_rds("data/pums_gap.rds")
pums_occ <- read_rds("data/pums_gap_occupancy.rds")
pums_bands <- read_rds("data/pums_ami_bands.rds")

gap_part <- pums_gap |>
  filter(basis == "Cumulative", band == thr,
         measure %in% c("renters", "affordable", "available", "shortage")) |>
  select(locality, measure, estimate) |>
  pivot_wider(names_from = measure, values_from = estimate) |>
  rename(need = renters, occupied_below = available)

occ_part <- pums_occ |>
  filter(band == thr, measure == "units_occupied_above") |>
  select(locality, occupied_higher = estimate)

## 3. Cost-burden frame (pums_ami_bands) ----
cb_part <- pums_bands |>
  filter(tenure == "Renter", ami_band %in% low_bands) |>
  summarise(
    bands_renters = sum(estimate),
    not_burdened = sum(cb_estimate_not_burdened),
    .by = locality
  )

# Zero or negative income: cost_burden is NA, which pums_ami.R folds into "not burdened"
zero_part <- read_rds("data/pums_ami.rds") |>
  filter(core3, tenure == "Renter", tenure_detail != "Renter, no cash rent",
         ami_band %in% low_bands, is.na(cost_burden)) |>
  summarise(zero_income = sum(WGTP), .by = locality) |>
  mutate(locality = as.character(locality))

## 4. Locality rows, then the core-3 total ----
sheet_loc <- gap_part |>
  filter(locality %in% locs) |>
  left_join(occ_part, join_by(locality)) |>
  left_join(cb_part, join_by(locality)) |>
  left_join(zero_part, join_by(locality)) |>
  mutate(
    no_cash_rent = bands_renters - need,
    pay_affordable = not_burdened - no_cash_rent,
    not_built = need - affordable,
    gap = need - pay_affordable,
    burdened_mismatch = occupied_below - pay_affordable,
    burdened_shortage = gap - burdened_mismatch
  ) |>
  select(locality, need, occupied_below, occupied_higher, not_built,
         pay_affordable, burdened_mismatch, burdened_shortage, gap,
         affordable, shortage, no_cash_rent, zero_income)

sheet_region <- sheet_loc |>
  summarise(across(-locality, sum)) |>
  mutate(locality = reg, .before = 1)

pums_gap_sheet <- bind_rows(sheet_loc, sheet_region) |>
  mutate(
    locality = as.character(locality),
    short_name = recode_values(
      locality,
      "Richmond city" ~ "Richmond",
      "Henrico County" ~ "Henrico",
      "Chesterfield County" ~ "Chesterfield",
      reg ~ "Core-3 total"
    ),
    .after = locality
  ) |>
  arrange(match(short_name, c("Richmond", "Henrico", "Chesterfield", "Core-3 total")))

## 5. Write output ----
write_rds(pums_gap_sheet, "data/pums_gap_sheet.rds")
export_csv(pums_gap_sheet, "pums_gap_sheet")
message("Wrote data/pums_gap_sheet.rds + data-out/pums_gap_sheet.csv")

## 6. Validate ----
d <- read_rds("data/pums_gap_sheet.rds")

# Structure
stopifnot(
  nrow(d) == 4,
  setequal(d$short_name, c("Richmond", "Henrico", "Chesterfield", "Core-3 total")),
  !anyNA(d |> select(-locality, -short_name)),
  # supply components sum to need
  all(abs(d$occupied_below + d$occupied_higher + d$not_built - d$need) < 1e-6),
  # outcome components sum to the occupied-below figure
  all(abs(d$pay_affordable + d$burdened_mismatch - d$occupied_below) < 1e-6),
  # gap = the two burdened components
  all(abs(d$burdened_mismatch + d$burdened_shortage - d$gap) < 1e-6),
  # zero-income renters are a subset of those paying affordable rents
  all(d$zero_income > 0 & d$zero_income < d$pay_affordable),
  # the shortage component is the pums_gap shortage
  all(abs(d$burdened_shortage - d$shortage) < 1e-6)
)

# The three localities sum to the pooled core-3 frame in pums_gap
pooled <- gap_part |> filter(locality == reg)
stopifnot(
  abs(pooled$need - d$need[d$short_name == "Core-3 total"]) < 1e-6,
  abs(pooled$occupied_below - d$occupied_below[d$short_name == "Core-3 total"]) < 1e-6
)

# Fact-sheet benchmarks (print PDF, 2026-11): logged, not gated
pdf_targets <- tribble(
  ~short_name,   ~need,  ~occupied_below, ~occupied_higher, ~not_built, ~pay_affordable, ~burdened_mismatch, ~burdened_shortage, ~gap,
  "Richmond",    25091,  14928,           6634,             3529,       4881,            10047,              10163,              20210,
  "Chesterfield",11003,  4510,            3859,             2634,       1270,            3240,               6493,               9733,
  "Henrico",     17715,  7851,            4565,             5299,       2469,            5382,               9864,               15246
)
cmp <- pdf_targets |>
  pivot_longer(-short_name, names_to = "component", values_to = "pdf") |>
  left_join(
    d |> select(short_name, need:gap) |>
      pivot_longer(-short_name, names_to = "component", values_to = "computed"),
    join_by(short_name, component)
  ) |>
  mutate(diff = round(computed) - pdf, status = if_else(diff == 0, "pass", "VARIANCE"))
print(cmp, n = Inf)
message(
  "Fact-sheet comparison: ", sum(cmp$status == "pass"), " of ", nrow(cmp), " match."
)
message("pums_gap_sheet.R validation passed.")
