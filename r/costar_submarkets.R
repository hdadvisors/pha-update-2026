# costar_submarkets.R ----
# What:   Quarterly multifamily asking rent, effective rent, and vacancy for the 10
#         CoStar submarkets that fall inside the four primary localities.
# Source: CoStar multifamily submarket export (manual drop), 2016 Q1 - 2026 Q3 QTD.
#         data/raw/costar/costar_submarkets_rr.xlsx
# Output: data/costar_submarkets.rds  (+ data-out/costar_submarkets.csv — costar_ prefix
#         stays private per .gitignore)

## 1. Setup ----
library(tidyverse)
library(readxl)
source("_common.R")   # export_csv()

dir.create("data", showWarnings = FALSE, recursive = TRUE)

raw_path <- "data/raw/costar/costar_submarkets_rr.xlsx"
stopifnot(file.exists(raw_path))

## 2. Read grid and name columns positionally ----
# Two-row header (group row + subheader row): skip both and assign names by position,
# confirmed against the subheader row on first inspection.
grid_names <- c(
  "period", "submarket", "inv_bldgs", "inv_units", "avg_sf",
  "ask_rent_unit", "ask_rent_sf", "ask_rent_growth",
  "eff_rent_unit", "eff_rent_sf", "eff_rent_growth", "concessions",
  "vac_units", "vac_pct", "vac_growth",
  "occ_units", "occ_pct", "occ_growth",
  "abs_units", "abs_pct",
  "uc_bldgs", "uc_units", "uc_pct",
  "del_bldgs", "del_units", "del_pct"
)

raw <- read_excel(raw_path, sheet = "MultifamilyDataGrid", skip = 2,
                  col_names = grid_names, col_types = "text")
message("Grid rows read: ", nrow(raw))

## 3. Keep primary-locality submarkets and tidy ----
# The 5 Richmond city and 2 Henrico submarkets, Hanover County, and the Chesterfield
# County and Midlothian submarkets map cleanly to a primary locality. The Chesterfield
# County submarket omits the Matoaca/Ettrick area, which CoStar assigns to the
# Petersburg submarket; Petersburg is dropped along with the secondary-locality
# submarkets (Goochland, Powhatan, New Kent, Charles City) and the Grand Total.
submarket_map <- tribble(
  ~submarket,                    ~locality,        ~label,
  "Downtown Richmond MF",        "Richmond city",  "Downtown",
  "East End MF",                 "Richmond city",  "East End",
  "Northside MF",                "Richmond city",  "Northside",
  "South Richmond MF",           "Richmond city",  "South Richmond",
  "West End MF",                 "Richmond city",  "West End",
  "Western Henrico County MF",   "Henrico",        "Western Henrico",
  "Eastern Henrico County MF",   "Henrico",        "Eastern Henrico",
  "Chesterfield County MF",      "Chesterfield",   "Chesterfield County",
  "Midlothian MF",               "Chesterfield",   "Midlothian",
  "Hanover County MF",           "Hanover",        "Hanover County"
)

# Current partial quarter ("QTD") dropped so the series ends on a full quarter.
all_rows <- raw |>
  filter(!str_detect(period, "QTD")) |>
  mutate(
    yr  = as.integer(str_sub(period, 1, 4)),
    qtr = as.integer(str_sub(period, 7, 7)),
    quarter = make_date(yr, (qtr - 1) * 3 + 1, 1),
    across(c(inv_units, ask_rent_unit, eff_rent_unit, vac_units, vac_pct,
             uc_units, del_units), as.numeric)
  )

costar_submarkets <- all_rows |>
  inner_join(submarket_map, by = "submarket") |>
  select(locality, submarket = label, period, quarter,
         units = inv_units, ask_rent = ask_rent_unit, eff_rent = eff_rent_unit,
         vac_units, vac_pct, uc_units, del_units) |>
  arrange(locality, submarket, quarter)

## 4. Write output ----
write_rds(costar_submarkets, "data/costar_submarkets.rds")
export_csv(costar_submarkets, "costar_submarkets")   # costar_ prefix -> gitignored, private
message("Wrote data/costar_submarkets.rds + data-out/costar_submarkets.csv")

## 5. Validate ----
d <- read_rds("data/costar_submarkets.rds")
latest_q <- max(d$quarter)

# Structural: all 10 submarkets, same full-quarter series, no missing rents or vacancy.
stopifnot(
  nrow(d) > 0,
  setequal(unique(d$submarket), submarket_map$label),
  n_distinct(d$period) == 42,                      # 2016 Q1 - 2026 Q2
  all(count(d, submarket)$n == 42),
  !anyNA(d$ask_rent),
  !anyNA(d$vac_pct),
  all(between(d$vac_pct, 0, 1)),
  all(between(d$ask_rent, 700, 2500))
)

# Same-vintage check against the file's own Grand Total: the 10 kept submarkets are a
# subset of the region, so their units must not exceed it.
gt_units <- all_rows |>
  filter(submarket == "Grand Total", quarter == latest_q) |> pull(inv_units)
kept_units <- d |> filter(quarter == latest_q) |> pull(units) |> sum()
stopifnot(kept_units <= gt_units)
message("Kept submarkets hold ", scales::percent(kept_units / gt_units, accuracy = 0.1),
        " of the region's CoStar inventory in ", unique(d$period[d$quarter == latest_q]))

# 2022 baseline: logged % change only, never a gate (CoStar revises history and the
# submarket boundaries may have shifted since the 2022 report).
baseline_path <- "data/baseline_2022.rds"
if (file.exists(baseline_path)) {
  b <- read_rds(baseline_path) |>
    filter(metric == "avg_asking_rent_submarket") |>
    select(geography, base_value = value, note)
  q2_2022 <- d |> filter(period == "2022 Q2") |>
    mutate(geography = case_when(
      submarket == "Northside" ~ "richmond_northside",
      submarket == "Midlothian" ~ "chesterfield_midlothian"
    )) |>
    filter(!is.na(geography)) |>
    select(geography, ask_rent)
  chk <- inner_join(b, q2_2022, by = "geography") |>
    mutate(pct_diff = ask_rent / base_value - 1)
  message("2022 Q2 asking rent vs 2022 Framework (log only):")
  print(chk)
}
message("costar_submarkets.R validation passed.")
