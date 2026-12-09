# chas_race.R ----
# What:   HUD CHAS cost burden by householder race/ethnicity and tenure -- the
#         race cut that complements chas.R's income-band cut (Table 7).
# Source: HUD CHAS 2018-2022 5-year table extract, pre-staged under
#         data/raw/chas/ (county file only). Column mapping is resolved from
#         the data dictionary, data/raw/chas/CHAS-data-dictionary-18-22.xlsx.
# Tables: Table 9 (tenure x race/ethnicity x housing cost burden). Race groups
#         are mutually exclusive: six non-Hispanic race groups plus Hispanic
#         (any race). No income bands in this table.
# Geos:   the 8 rr counties (sumlevel 050). No Ashland: the pooled regional
#         chapter uses `pha` only.
# Output: data/chas_race.rds  (+ data-out/chas_race.csv) -- long/tidy, one row
#         per geoid x tenure x race x burden. `race_group` collapses American
#         Indian/Alaska Native, Pacific Islander, and other/multiple races into
#         "Another race" for plotting; `race` keeps all seven CHAS groups.
#         "Not computed" (no/negative income) is dropped, as in chas_cb.

## 1. Setup ----
library(tidyverse)
library(readxl)
library(janitor)
source("_common.R")   # rr; export_csv()

dir.create("data", showWarnings = FALSE, recursive = TRUE)

dict_path <- "data/raw/chas/CHAS-data-dictionary-18-22.xlsx"
t9_path   <- "data/raw/chas/050/050/Table9.csv"
stopifnot(file.exists(dict_path), file.exists(t9_path))

## 2. Resolve column mappings from the data dictionary ----
t9_dict_all <- read_excel(dict_path, sheet = "Table 9") |>
  clean_names() |>
  mutate(
    est_col = str_to_lower(column_name),
    moe_col = str_replace(est_col, "_est", "_moe"),
    tenure = recode_values(
      tenure,
      "Owner occupied"  ~ "Owner",
      "Renter occupied" ~ "Renter",
      default = NA
    ),
    race = recode_values(
      race_ethnicity,
      "White alone, non-Hispanic"                            ~ "White",
      "Black or African-American alone, non-Hispanic"        ~ "Black",
      "Asian alone, non-Hispanic"                            ~ "Asian",
      "American Indian or Alaska Native alone, non-Hispanic" ~ "American Indian or Alaska Native",
      "Pacific Islander alone, non-Hispanic"                 ~ "Pacific Islander",
      "Hispanic, any race"                                   ~ "Hispanic",
      "other (including multiple races, non-Hispanic)"       ~ "Other or multiple races",
      default = NA
    ),
    burden = recode_values(
      cost_burden,
      "less than or equal to 30%"                      ~ "Not cost-burdened",
      "greater than 30% but less than or equal to 50%" ~ "Cost-burdened",
      "greater than 50%"                               ~ "Severely cost-burdened",
      "not computed (no/negative income)"              ~ "Not computed",
      default = NA
    )
  )

t9_dict <- t9_dict_all |>
  filter(line_type == "Detail", !is.na(tenure), !is.na(race), !is.na(burden)) |>
  select(est_col, moe_col, tenure, race, burden)

# Race subtotals (burden "All") and tenure subtotals (race "All"), kept for
# the structural checks in section 6.
t9_race_sub <- t9_dict_all |>
  filter(race_ethnicity != "All", cost_burden == "All", !is.na(tenure)) |>
  select(est_col, tenure, race)
t9_tenure_sub <- t9_dict_all |>
  filter(race_ethnicity == "All", cost_burden == "All", !is.na(tenure)) |>
  select(est_col, tenure)

stopifnot(
  nrow(t9_dict) == 2 * 7 * 4,   # 2 tenures x 7 race groups x 4 burden categories
  nrow(t9_race_sub) == 2 * 7,
  nrow(t9_tenure_sub) == 2
)
message("Resolved ", nrow(t9_dict), " Table 9 detail columns from the data dictionary.")

## 3. Read the county table, 8 rr localities ----
raw9 <- read_csv(t9_path, col_types = cols(.default = "c")) |>
  clean_names() |>
  mutate(fips = str_sub(geoid, -5)) |>
  filter(fips %in% rr) |>
  mutate(name = str_remove(name, ", Virginia$")) |>
  select(fips, name, all_of(c(t9_dict$est_col, t9_dict$moe_col,
                              t9_race_sub$est_col, t9_tenure_sub$est_col))) |>
  mutate(across(-c(fips, name), as.numeric))

stopifnot(nrow(raw9) == length(rr))

## 4. Reshape to long and attach labels ----
est_long <- raw9 |>
  select(fips, name, all_of(t9_dict$est_col)) |>
  pivot_longer(-c(fips, name), names_to = "est_col", values_to = "estimate")
moe_long <- raw9 |>
  select(fips, name, all_of(t9_dict$moe_col)) |>
  pivot_longer(-c(fips, name), names_to = "moe_col", values_to = "moe")

race_levels <- c("White", "Black", "Asian", "Hispanic",
                 "American Indian or Alaska Native", "Pacific Islander",
                 "Other or multiple races")

chas_race <- t9_dict |>
  left_join(est_long, by = "est_col", relationship = "many-to-many") |>
  left_join(moe_long, by = c("moe_col", "fips", "name")) |>
  filter(burden != "Not computed") |>
  rename(geoid = fips) |>
  mutate(
    race_group = fct_collapse(
      factor(race, levels = race_levels),
      "Another race" = c("American Indian or Alaska Native", "Pacific Islander",
                         "Other or multiple races")
    ),
    race   = factor(race, levels = race_levels),
    burden = factor(burden, levels = c("Not cost-burdened", "Cost-burdened",
                                       "Severely cost-burdened")),
    # Same CV guard as chas.R: zero/absent MOE on a positive estimate is a
    # controlled value (CV 0); only a zero/absent estimate leaves CV undefined.
    cv = case_when(
      is.na(estimate) | estimate <= 0 ~ NA_real_,
      is.na(moe) | moe == 0           ~ 0,
      .default = (moe / 1.645) / estimate * 100
    )
  ) |>
  select(geoid, name, tenure, race, race_group, burden, estimate, moe, cv) |>
  arrange(geoid, tenure, race, burden)

## 5. Write output ----
write_rds(chas_race, "data/chas_race.rds")
export_csv(chas_race, "chas_race")
message("Wrote data/chas_race.rds + data-out/chas_race.csv (", nrow(chas_race), " rows)")

## 6. Validate ----
d <- read_rds("data/chas_race.rds")

stopifnot(
  setequal(unique(d$geoid), unname(rr)),
  nrow(distinct(d, geoid, tenure, race, burden)) == length(rr) * 2 * 7 * 3,
  !anyNA(d$estimate),
  all(d$estimate >= 0)
)

# CHAS rounds every cell to the nearest 5, so published subtotals differ from
# the sum of their cells by rounding. Tolerance is 5 per cell summed.
# Race subtotal = its 4 burden cells (3 kept + "not computed", dropped above).
raw_detail <- t9_dict_all |>
  filter(line_type == "Detail", !is.na(tenure), !is.na(race)) |>
  summarise(cells = list(est_col), .by = c(tenure, race))
race_check <- pmap(
  list(raw_detail$tenure, raw_detail$race, raw_detail$cells),
  \(ten, rc, cols) {
    sub_col <- t9_race_sub$est_col[t9_race_sub$tenure == ten & t9_race_sub$race == rc]
    tibble(
      tenure = ten, race = rc, fips = raw9$fips,
      cell_sum = rowSums(raw9[cols]),
      subtotal = raw9[[sub_col]]
    )
  }
) |> list_rbind()
stopifnot(all(abs(race_check$cell_sum - race_check$subtotal) <= 5 * 4))

# Tenure subtotal = its 7 race subtotals.
tenure_check <- map(c("Owner", "Renter"), \(ten) {
  tibble(
    tenure = ten, fips = raw9$fips,
    race_sum = rowSums(raw9[t9_race_sub$est_col[t9_race_sub$tenure == ten]]),
    subtotal = raw9[[t9_tenure_sub$est_col[t9_tenure_sub$tenure == ten]]]
  )
}) |> list_rbind()
stopifnot(all(abs(tenure_check$race_sum - tenure_check$subtotal) <= 5 * 7))

# Same-vintage cross-check against Table 7 (chas_cb): computed households by
# tenure, regional. Different tables round independently, so allow 1%.
chas_cb <- read_rds("data/chas_cb.rds")
cb_tot <- chas_cb |> filter(geoid %in% rr) |>
  summarise(cb = sum(estimate), .by = tenure)
race_tot <- d |> summarise(race = sum(estimate), .by = tenure)
cmp <- left_join(cb_tot, race_tot, by = "tenure") |>
  mutate(pct_diff = (race - cb) / cb)
message("Table 9 vs Table 7 computed households by tenure:")
print(cmp)
stopifnot(all(abs(cmp$pct_diff) <= 0.01))

# Chapter sanity numbers, logged: regional 30%+ burden by race and tenure.
reg <- d |>
  summarise(estimate = sum(estimate), .by = c(tenure, race_group, burden)) |>
  mutate(share = estimate / sum(estimate), .by = c(tenure, race_group)) |>
  filter(burden != "Not cost-burdened") |>
  summarise(burdened = sum(share), n = sum(estimate), .by = c(tenure, race_group))
message("Regional 30%+ burden share by race and tenure (8 localities, CHAS 2018-2022):")
print(reg)

message("chas_race.R validation passed.")
