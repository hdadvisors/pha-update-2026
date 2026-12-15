# acs_age.R ----
# What:   Older-adult population trend for the demand chapter -- residents 55-64,
#         65-74, and 75+ (both sexes combined) plus total population, for the four
#         core localities at three ACS 5-year vintages.
# Source: tidycensus ACS 5-year 2010-2014, 2015-2019, 2020-2024 (endpoints 2014,
#         2019, 2024; the same vintages r/acs_income.R trends)
# Tables: B01001 (sex by age). Variable codes are stable across these vintages:
#         male 017-019 / 020-022 / 023-025, female 041-043 / 044-046 / 047-049.
# Output: data/acs_age.rds  (+ data-out/acs_age.csv)
# Note:   r/acs_demographics.R keeps the 2024-only B01001 for the profile pages;
#         this script is the trended age cut, kept separate so those readers never
#         see three vintages.

## 1. Setup ----
library(tidyverse)
library(tidycensus)
library(janitor)
source("_common.R")   # pha; export_csv()

if (Sys.getenv("CENSUS_API_KEY") == "") {
  renviron_path <- file.path(Sys.getenv("USERPROFILE"), "Documents", ".Renviron")
  if (file.exists(renviron_path)) readRenviron(renviron_path)
}
message("CENSUS_API_KEY present: ", Sys.getenv("CENSUS_API_KEY") != "")

dir.create("data", showWarnings = FALSE, recursive = TRUE)

years <- c(2014, 2019, 2024)

## 2. Pull and band B01001 ----
band_vars <- list(
  "Total"  = "B01001_001",
  "55-64"  = sprintf("B01001_%03d", c(17:19, 41:43)),
  "65-74"  = sprintf("B01001_%03d", c(20:22, 44:46)),
  "75+"    = sprintf("B01001_%03d", c(23:25, 47:49))
)
band_lookup <- band_vars |>
  imap(\(v, band) tibble(variable = v, age_group = band)) |>
  list_rbind()

message("Pulling B01001 for ", paste(years, collapse = ", "), "...")
acs_age <- map(years, \(yr) {
  get_acs(geography = "county", state = "VA", table = "B01001",
          year = yr, survey = "acs5", cache_table = TRUE) |>
    clean_names() |>
    filter(geoid %in% pha) |>
    inner_join(band_lookup, by = "variable") |>
    # Derived-sum MOE: root sum of squares across the component cells. The Total row
    # is a controlled count with no published MOE, so it carries 0.
    summarise(
      estimate = sum(estimate),
      moe      = sqrt(sum(moe^2, na.rm = TRUE)),
      .by      = c(geoid, name, age_group)
    ) |>
    mutate(year = yr)
}) |>
  list_rbind() |>
  mutate(
    age_group = factor(age_group, levels = c("55-64", "65-74", "75+", "Total")),
    cv = if_else(estimate > 0, (moe / 1.645) / estimate * 100, NA_real_)  # 0-100 scale
  ) |>
  select(geoid, name, year, age_group, estimate, moe, cv) |>
  arrange(year, geoid, age_group)
message("B01001 banded: ", nrow(acs_age), " rows")

## 3. Write output ----
write_rds(acs_age, "data/acs_age.rds")
export_csv(acs_age, "acs_age")
message("Wrote data/acs_age.rds + data-out/acs_age.csv")

## 4. Validate ----
d <- read_rds("data/acs_age.rds")

# Structure only: 4 localities x 3 vintages x 4 bands, no all-NA column, and the three
# older bands must be a subset of the total in every locality-year.
stopifnot(
  nrow(d) == length(pha) * length(years) * 4,
  setequal(d$geoid, unname(pha)),
  setequal(d$year, years),
  !anyNA(d$estimate),
  !all(is.na(d$cv))
)
check <- d |>
  summarise(older = sum(estimate[age_group != "Total"]),
            total = estimate[age_group == "Total"], .by = c(geoid, year))
stopifnot(all(check$older < check$total))

# Logged, not gated: regional counts and shares by vintage, and the 2014-2024 change.
region <- d |>
  summarise(estimate = sum(estimate), .by = c(year, age_group)) |>
  mutate(share = estimate / estimate[age_group == "Total"], .by = year)
print(region |> arrange(age_group, year), n = Inf)
print(region |> filter(age_group != "Total") |>
        summarise(pct_chg_2014_2024 = estimate[year == 2024] / estimate[year == 2014] - 1,
                  pct_chg_2019_2024 = estimate[year == 2024] / estimate[year == 2019] - 1,
                  .by = age_group))

# Reliability: county-level older-adult bands are large cells; report the worst CV.
message("Max CV across rows: ", round(max(d$cv, na.rm = TRUE), 1))
message("acs_age.R validation passed.")
