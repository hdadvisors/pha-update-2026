# lihtc.R ----
# What:   LIHTC properties in the four core localities (the `pha` set), from Virginia
#         Housing's award data as processed by HFV's preservation-dashboard. This is the
#         source of truth for LIHTC in rental.qmd; NHPD supplies only the non-LIHTC
#         programs (see r/assisted_universe.R).
# Source: R:/hfv/preservation-dashboard, copied by hand into data/raw/lihtc/:
#           vh_property_summary.rds  <- data/dashboard/master_property_summary_enriched.rds
#                                       (one row per HFV property, phases consolidated)
#           vh_awards.rds            <- data/processed/app/master_final.rds
#                                       (one row per award, keyed on vhda_number)
#         Underlying file is VH's DataSharing export dated 2025-09-15. The dashboard
#         deliberately stays on that vintage: the 2026-02-04 export has no credit-type or
#         allocation-year fields.
# Note:   LICENSED. Virginia Housing granted use of this data, not redistribution. The
#         property-level outputs are gitignored; only the aggregate CSV is committed.
#         11 core properties carry compliance_end = 2099-12-31. They are built, in-service
#         properties (allocations 2004-2023), not pipeline placeholders; VH records an
#         extended-use period with no near-term end. Kept, and labelled "Extended use".
#         total_lihtc_units sums awards, so a re-syndicated property can be overstated
#         (flagged in `has_resyndication`; not netted out, per the source repo).
# Output: data/lihtc.rds (property level, gitignored)
#         data-out/lihtc_summary.csv (locality x expiration window, aggregate)
#         data/lihtc_pipeline.rds + data-out/lihtc_pipeline.csv (recent awards without
#         compliance data, by cycle year, aggregate)

## 1. Setup ----
library(tidyverse)
library(lubridate)
source("_common.R")   # pha; export_csv()

path <- "data/raw/lihtc/vh_property_summary.rds"
stopifnot(file.exists(path))

## 2. Read and filter to the four core localities ----
raw <- read_rds(path)
message("VH LIHTC properties, statewide: ", nrow(raw))

## 3. Build the property frame and expiration window ----
# Window is cut on the EARLIEST compliance end across a property's awards: the first date
# any of its restricted units could leave the program. Staggered awards therefore land in
# the earliest window. This is the dashboard's own convention.
lihtc <- raw |>
  filter(locality_fips %in% pha) |>
  mutate(
    geoid          = locality_fips,
    locality       = str_remove(locality, " County$") |> str_to_title(),
    extended_use   = year(latest_compliance_end) >= 2099,
    first_end      = if_else(extended_use, as.Date(NA), earliest_compliance_end),
    already_ended  = !extended_use & year(first_end) <= 2025,  # past end date at data vintage
    expire_window  = case_when(
      extended_use          ~ "Extended use (2099)",
      year(first_end) <= 2030 ~ "2026-2030",
      year(first_end) <= 2035 ~ "2031-2035",
      year(first_end) <= 2040 ~ "2036-2040",
      .default                = "2041 and later"
    ),
    expire_window = factor(expire_window, levels = c(
      "2026-2030", "2031-2035", "2036-2040", "2041 and later", "Extended use (2099)"
    ))
  ) |>
  select(
    hfv_property_id, property_name, geoid, locality, address, latitude, longitude,
    total_units, lihtc_units = total_lihtc_units, n_awards = num_phases,
    credit_types, allocation_years, first_end, last_end = latest_compliance_end,
    extended_use, already_ended, expire_window,
    has_resyndication, units_possibly_double_counted,
    current_owner_type, building_class
  )

## 3b. Recent awards not yet in the compliance data ----
# VH's public property listing (as of 2025-02-13) carries awards that the DataSharing file
# does not yet hold compliance periods for, almost all 2020-2025 allocations. They are not
# in `lihtc` (no compliance end to window on), so count them here for the chapter's caveat.
# Aggregate only: no property names leave this script.
listing_path <- "data/raw/lihtc/vh-lihtc-property-listing.xlsx"
stopifnot(file.exists(listing_path))
core_names <- c("Chesterfield County", "Hanover County", "Henrico County", "Richmond City")
awards <- read_rds("data/raw/lihtc/vh_awards.rds")
lihtc_pipeline <- readxl::read_excel(listing_path, skip = 1, guess_max = 5000) |>
  janitor::clean_names() |>
  filter(jurisdiction %in% core_names, !vhda_number %in% awards$vhda_number) |>
  mutate(cycle_year = as.integer(str_extract(cycle_name, "^\\d{4}"))) |>
  summarise(awards = n(), tax_credit_units = sum(tax_credit_units, na.rm = TRUE),
            .by = cycle_year) |>
  arrange(cycle_year)

## 4. Write output ----
write_rds(lihtc, "data/lihtc.rds")
write_rds(lihtc_pipeline, "data/lihtc_pipeline.rds")
export_csv(lihtc_pipeline, "lihtc_pipeline")

lihtc_summary <- lihtc |>
  summarise(properties = n(), lihtc_units = sum(lihtc_units), .by = c(locality, expire_window)) |>
  arrange(locality, expire_window)
export_csv(lihtc_summary, "lihtc_summary")
message("Wrote data/lihtc.rds + data-out/lihtc_summary.csv (", nrow(lihtc), " core properties)")

## 5. Validate ----
d <- read_rds("data/lihtc.rds")
stopifnot(
  nrow(d) > 0,
  all(d$geoid %in% pha),
  n_distinct(d$geoid) == length(pha),        # every core locality represented
  !anyDuplicated(d$hfv_property_id),
  all(d$lihtc_units >= 0),
  !anyNA(d$expire_window),
  !anyNA(d$total_units)
)

message("Properties: ", nrow(d), "; LIHTC units: ", scales::comma(sum(d$lihtc_units)))
print(d |> summarise(properties = n(), units = sum(lihtc_units), .by = expire_window) |> arrange(expire_window))
message("Already past end date at data vintage (2025): ", sum(d$already_ended), " properties, ",
        scales::comma(sum(d$lihtc_units[d$already_ended])), " units")
message("Listing awards not in compliance data: ", sum(lihtc_pipeline$awards), " awards, ",
        scales::comma(sum(lihtc_pipeline$tax_credit_units)), " tax-credit units")
print(lihtc_pipeline)
message("Re-syndicated: ",sum(d$has_resyndication), " properties; up to ",
        sum(d$units_possibly_double_counted, na.rm = TRUE), " units possibly double-counted")

# Comparison with the NHPD LIHTC flag (logged, never a gate: different sources and vintages)
if (file.exists("data/nhpd.rds")) {
  nh <- read_rds("data/nhpd.rds") |> filter(geoid %in% pha, lihtc)
  message("NHPD LIHTC-flagged: ", nrow(nh), " properties, ",
          scales::comma(sum(nh$total_units, na.rm = TRUE)), " units  vs  VH: ",
          nrow(d), " properties, ", scales::comma(sum(d$lihtc_units)), " LIHTC units")
}
message("lihtc.R validation passed.")
