# assisted_universe.R ----
# What:   One classified table of assisted rental properties in the four core localities.
#         Virginia Housing's LIHTC records (data/lihtc.rds) are the source of truth for
#         LIHTC. NHPD supplies every other program and tells us which LIHTC properties
#         also carry another subsidy. Feeds rental.qmd's LIHTC-vs-other figures.
# Source: data/lihtc.rds (r/lihtc.R); data/nhpd.rds (r/nhpd.R); latitude/longitude from
#         data/raw/nhpd/nhpd_virginia.xlsx (nhpd.rds does not carry coordinates).
# Method: Each NHPD property is matched to at most one VH LIHTC property.
#         Three passes, strictest first (see section 2): near + similar name or unit count;
#         within 500 m + close name; same county + near-exact name.
#         A matched NHPD record is NOT a separate property: its units are already counted
#         in the VH property. If it carries rental assistance, the VH property becomes
#         "LIHTC with additional subsidy". Unmatched NHPD properties are non-LIHTC, even if
#         NHPD flags LIHTC on them (VH flagged NHPD's LIHTC records as unreliable); those are
#         kept visible in `nhpd_lihtc_unverified`.
#         Additional subsidy = active Section 8, public housing, project-based vouchers,
#         Section 202, 236, RHS 515 or 538. HOME, NHTF, FHA insurance and state programs are
#         capital or financing layers and do not trigger the label.
# Output: data/assisted_universe.rds (property level, gitignored: contains VH data)
#         data-out/assisted_universe_summary.csv (program group x expiration window)

## 1. Setup ----
library(tidyverse)
library(readxl)
library(janitor)
library(lubridate)
source("_common.R")   # pha; export_csv()

stopifnot(file.exists("data/lihtc.rds"), file.exists("data/nhpd.rds"),
          file.exists("data/raw/nhpd/nhpd_virginia.xlsx"))

lihtc <- read_rds("data/lihtc.rds")
nhpd  <- read_rds("data/nhpd.rds") |> filter(geoid %in% pha)

coords <- suppressWarnings(read_excel("data/raw/nhpd/nhpd_virginia.xlsx", guess_max = 5000)) |>
  clean_names() |>
  select(nhpd_property_id, latitude, longitude)
nhpd <- nhpd |> left_join(coords, by = "nhpd_property_id")
stopifnot(!anyNA(nhpd$latitude), !anyNA(nhpd$longitude))

## 2. Match NHPD to VH ----
hav_m <- function(lat1, lon1, lat2, lon2) {          # great-circle distance in metres
  r <- 6371000; k <- pi / 180
  a <- sin((lat2 - lat1) * k / 2)^2 +
    cos(lat1 * k) * cos(lat2 * k) * sin((lon2 - lon1) * k / 2)^2
  2 * r * asin(sqrt(a))
}
norm_name <- function(x) {
  x |> str_to_lower() |> str_remove_all("\\b(apartments?|apts?|the|at|of|and|aka|llc|lp|phase|ii|iii|i)\\b") |>
    str_replace_all("[^a-z0-9 ]", " ") |> str_squish()
}
name_sim <- function(a, b) {                          # Jaccard overlap of name tokens
  ta <- str_split(norm_name(a), " ")[[1]]; tb <- str_split(norm_name(b), " ")[[1]]
  ta <- setdiff(ta, ""); tb <- setdiff(tb, "")
  if (!length(ta) || !length(tb)) return(0)
  length(intersect(ta, tb)) / length(union(ta, tb))
}

vh_xy <- lihtc |> select(hfv_property_id, vh_geoid = geoid, vh_name = property_name,
                         vh_lat = latitude, vh_lon = longitude, vh_units = total_units)

# Pass 1: within 150 m, and either a similar name, or (with no name overlap, e.g. a renamed
#         redevelopment) within 75 m and a near-identical unit count.
# Pass 2: within 500 m and a close name match.
# Pass 3: same county, near-exact name, unit counts within 2x, any distance. Catches VH
#         properties whose coordinates are missing or off (8 VH properties have none; a few
#         others sit kilometres from NHPD's point, e.g. Broadwater I, Cary 2000).
cand <- nhpd |>
  select(nhpd_property_id, nhpd_geoid = geoid, nhpd_name = property_name,
         lat = latitude, lon = longitude, nhpd_units = total_units) |>
  cross_join(vh_xy) |>
  mutate(
    dist_m = hav_m(lat, lon, vh_lat, vh_lon),                # NA when VH has no coordinates
    sim    = map2_dbl(nhpd_name, vh_name, name_sim),
    ratio  = nhpd_units / vh_units,
    pass   = case_when(
      coalesce(dist_m <= 150, FALSE) & (sim >= 0.3 |
        (coalesce(dist_m <= 75, FALSE) & between(ratio, 0.8, 1.25))) ~ 1L,
      coalesce(dist_m <= 500, FALSE) & sim >= 0.5                   ~ 2L,
      nhpd_geoid == vh_geoid & sim >= 0.8 & between(ratio, 0.5, 2)  ~ 3L,
      .default = NA_integer_
    )
  ) |>
  filter(!is.na(pass)) |>
  # best VH property per NHPD record: earlier pass, then name, then distance
  arrange(nhpd_property_id, pass, desc(sim), dist_m) |>
  slice_head(n = 1, by = nhpd_property_id)

## 3. Classify ----
sub_cols <- c("number_active_section8", "number_active_public_housing", "number_active_pbv",
              "number_active_section202", "number_active_section236",
              "number_active_section515", "number_active_section538")
nhpd <- nhpd |>
  mutate(
    ra_subsidy = if_any(all_of(sub_cols), \(x) coalesce(x, 0) > 0)
  ) |>
  left_join(select(cand, nhpd_property_id, hfv_property_id, match_pass = pass, match_dist_m = dist_m),
            by = "nhpd_property_id")

# LIHTC properties: flag additional subsidy from matched NHPD records
addl <- nhpd |>
  filter(!is.na(hfv_property_id)) |>
  summarise(additional_subsidy = any(ra_subsidy), .by = hfv_property_id)

lihtc_rows <- lihtc |>
  left_join(addl, by = "hfv_property_id") |>
  mutate(
    additional_subsidy = coalesce(additional_subsidy, FALSE),
    program_group = if_else(additional_subsidy, "LIHTC with additional subsidy", "LIHTC only"),
    units = lihtc_units,
    end_date = first_end,
    nhpd_lihtc_unverified = FALSE
  ) |>
  select(id = hfv_property_id, property_name, geoid, program_group, units, end_date,
         expire_window, extended_use, nhpd_lihtc_unverified)

# Non-LIHTC: NHPD records with no VH match. Priority: public housing > Section 8 and other
# HUD rental assistance > other programs.
other_rows <- nhpd |>
  filter(is.na(hfv_property_id)) |>
  mutate(
    program_group = case_when(
      coalesce(number_active_public_housing, 0) > 0 ~ "Public housing",
      coalesce(number_active_section8, 0) > 0 |
        coalesce(number_active_pbv, 0) > 0           ~ "Project-based Section 8",
      .default = "Other programs"
    ),
    units = total_units,
    end_date = latest_end_date,
    extended_use = FALSE,
    nhpd_lihtc_unverified = lihtc
  ) |>
  select(id = nhpd_property_id, property_name, geoid, program_group, units, end_date,
         expire_window, extended_use, nhpd_lihtc_unverified) |>
  mutate(id = as.character(id), expire_window = as.character(expire_window))

group_levels <- c("LIHTC only", "LIHTC with additional subsidy",
                  "Project-based Section 8", "Public housing", "Other programs")
window_levels <- c("2026-2030", "2031-2035", "2036-2040", "2041 and later",
                   "Extended use (2099)", "No listed expiration")

universe <- bind_rows(
  mutate(lihtc_rows, id = as.character(id), expire_window = as.character(expire_window), source = "VH"),
  mutate(other_rows, source = "NHPD")
) |>
  mutate(
    program_group = factor(program_group, levels = group_levels),
    expire_window = factor(expire_window, levels = window_levels),
    is_lihtc = str_starts(as.character(program_group), "LIHTC")
  )

## 4. Write output ----
write_rds(universe, "data/assisted_universe.rds")
summary_tbl <- universe |>
  summarise(properties = n(), units = sum(units, na.rm = TRUE), .by = c(program_group, expire_window)) |>
  arrange(program_group, expire_window)
export_csv(summary_tbl, "assisted_universe_summary")
message("Wrote data/assisted_universe.rds + data-out/assisted_universe_summary.csv")

## 5. Validate ----
d <- read_rds("data/assisted_universe.rds")
stopifnot(
  nrow(d) > 0,
  all(d$geoid %in% pha),
  !anyNA(d$program_group),
  !anyNA(d$expire_window),
  !anyDuplicated(d[d$source == "VH", "id"]),
  # every VH property appears exactly once, and every NHPD record is either matched or listed
  sum(d$source == "VH") == nrow(lihtc),
  sum(d$source == "NHPD") + sum(!is.na(nhpd$hfv_property_id)) == nrow(nhpd)
)

print(d |> summarise(properties = n(), units = sum(units, na.rm = TRUE), .by = program_group) |>
        arrange(program_group))
message("LIHTC share of assisted units: ",
        scales::percent(sum(d$units[d$is_lihtc], na.rm = TRUE) / sum(d$units, na.rm = TRUE), accuracy = 0.1))
message("Matched NHPD records: ", sum(!is.na(nhpd$hfv_property_id)), " of ", nrow(nhpd),
        " (pass 1: ", sum(nhpd$match_pass == 1, na.rm = TRUE),
        ", pass 2: ", sum(nhpd$match_pass == 2, na.rm = TRUE),
        ", pass 3: ", sum(nhpd$match_pass == 3, na.rm = TRUE), ")")
message("NHPD LIHTC-flagged, no VH match (kept as non-LIHTC): ",
        sum(d$nhpd_lihtc_unverified), " properties, ",
        scales::comma(sum(d$units[d$nhpd_lihtc_unverified], na.rm = TRUE)), " units")
message("VH properties with no NHPD record: ", sum(!lihtc$hfv_property_id %in% nhpd$hfv_property_id),
        " (expected: LIHTC-only properties are absent from NHPD or unmatched)")

# Pairs for human review: lowest-confidence matches and large NHPD records left unmatched
cat("\n-- Pass-2 and distant matches (review) --\n")
print(cand |> filter(pass >= 2 | dist_m > 100 | sim < 0.3) |>
        select(nhpd_name, vh_name, dist_m, sim, ratio, pass) |> mutate(across(where(is.numeric), \(x) round(x, 2))), n = 40)
cat("\n-- Unmatched NHPD with 100+ units (review) --\n")
print(nhpd |> filter(is.na(hfv_property_id), total_units >= 100) |>
        select(property_name, total_units, lihtc, number_active_section8, number_active_public_housing), n = 40)
message("assisted_universe.R validation passed.")
