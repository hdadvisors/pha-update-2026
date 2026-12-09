# acs_local_extra.R ----
# What:   ACS pulls the local summary pages need that no other script covers:
#         median household income by tenure (B25119) and annual median gross rent
#         vintages (B25064, 2020-2024) so the ACS-rent localities can show a
#         2020 -> 2024 change on 5-year estimates. Kept separate from the
#         existing ACS scripts so their scope is unchanged.
# Source: tidycensus ACS 5-year, county geography, 8 rr localities.
#         Ashland (place 5103368) is deferred until the Ashland page is built.
# Tables: B25119  median household income by tenure (_001 all, _002 owner, _003 renter)
#         B25064  median gross rent
# Output: data/acs_local_extra.rds  (+ data-out/acs_local_extra.csv)

## 1. Setup ----
library(tidyverse)
library(tidycensus)
library(janitor)
source("_common.R")   # rr; flag_reliability(); export_csv()

if (Sys.getenv("CENSUS_API_KEY") == "") {
  renviron_path <- file.path(Sys.getenv("USERPROFILE"), "Documents", ".Renviron")
  if (file.exists(renviron_path)) readRenviron(renviron_path)
}
message("CENSUS_API_KEY present: ", Sys.getenv("CENSUS_API_KEY") != "")

dir.create("data", showWarnings = FALSE, recursive = TRUE)

## 2. Pull helper ----
# County rows for the rr localities, tagged with year and a 0-100 CV.
# A zero or absent MOE on a positive estimate is a controlled value (CV 0).
pull_county <- function(table, yr) {
  get_acs(geography = "county", state = "VA", table = table,
          year = yr, survey = "acs5", cache_table = TRUE) |>
    clean_names() |>
    filter(geoid %in% rr) |>
    mutate(
      year = yr,
      table = table,
      cv = case_when(
        is.na(estimate) ~ NA_real_,
        estimate > 0 & (is.na(moe) | moe == 0) ~ 0,
        estimate > 0 ~ (moe / 1.645) / estimate * 100,
        .default = NA_real_
      )
    )
}

## 3. B25119 median income by tenure ----
message("Pulling B25119 (2019, 2024)...")
income_tenure <- c(2019, 2024) |>
  map(\(yr) pull_county("B25119", yr)) |>
  list_rbind() |>
  mutate(tenure = recode_values(
    variable,
    "B25119_001" ~ "All households",
    "B25119_002" ~ "Owner",
    "B25119_003" ~ "Renter",
    default = NA_character_
  )) |>
  filter(!is.na(tenure))

## 4. B25064 median gross rent, annual vintages ----
message("Pulling B25064 (2020-2024)...")
gross_rent <- 2020:2024 |>
  map(\(yr) pull_county("B25064", yr)) |>
  list_rbind() |>
  filter(variable == "B25064_001") |>
  mutate(measure = "Median gross rent")

## 5. Write output ----
acs_local_extra <- list(income_tenure = income_tenure, gross_rent = gross_rent)
write_rds(acs_local_extra, "data/acs_local_extra.rds")
export_csv(
  bind_rows(
    income_tenure |> select(geoid, name, year, table, variable, label = tenure, estimate, moe, cv),
    gross_rent |> select(geoid, name, year, table, variable, label = measure, estimate, moe, cv)
  ) |> mutate(reliability = flag_reliability(pick(everything()))$reliability),
  "acs_local_extra"
)
message("Wrote data/acs_local_extra.rds + data-out/acs_local_extra.csv")

## 6. Validate ----
d <- read_rds("data/acs_local_extra.rds")
stopifnot(
  all(rr %in% d$income_tenure$geoid),
  all(rr %in% d$gross_rent$geoid),
  setequal(unique(d$gross_rent$year), 2020:2024),
  !anyNA(d$income_tenure$estimate),
  !anyNA(d$gross_rent$estimate)
)

# Benchmarks against the print fact sheets (PDF; logged, not gated).
pdf_rent <- tribble(
  ~geoid,  ~short,         ~pdf_2024, ~pdf_chg,
  "51127", "New Kent",     1721,      0.62,
  "51036", "Charles City", 1099,      0.31,
  "51075", "Goochland",    1614,      0.43,
  "51145", "Powhatan",     1168,      0.04
)
cmp <- d$gross_rent |>
  filter(geoid %in% pdf_rent$geoid, year %in% c(2020, 2024)) |>
  select(geoid, year, estimate) |>
  pivot_wider(names_from = year, values_from = estimate, names_prefix = "y") |>
  mutate(chg = y2024 / y2020 - 1) |>
  left_join(pdf_rent, by = "geoid") |>
  mutate(rent_diff = y2024 - pdf_2024, chg_diff_pts = round((chg - pdf_chg) * 100, 1))
message("B25064 vs. PDF (ACS-rent localities):")
print(cmp, width = Inf)

message("Richmond B25119 2024: ",
        paste(d$income_tenure |> filter(geoid == "51760", year == 2024) |>
                transmute(x = paste(tenure, estimate)) |> pull(x), collapse = " | "))
message("acs_local_extra.R validation passed.")
