# own_income_needed.R ----
# What:   Annual minimum household income needed to buy the median-priced home, for the
#         four core localities and the core localities combined. Same affordability
#         method as the local summary pages (r/affordcalc.R: 10% down, 30-year fixed,
#         1% tax, $1,500 insurance, PITI at or below 28% of gross income).
# Source: data/mls_stats_annual.rds (r/mls_stats.R; annual pooled median sale price,
#         "All" sales) and data/fred.rds (r/fred.R; PMMS monthly average rate).
# Output: data/own_income_needed.rds  (+ data-out/mls_own_income_needed.csv, private)
#
# Price = median sale price over all sales in the calendar year, rounded to the nearest
# $100 (the local-summary display basis). Rate = mean of the 12 monthly PMMS averages.
# Complete calendar years (12 months of sales and 12 months of PMMS) are kept, plus the
# latest year if it is partial (flagged ytd = TRUE; its rate averages only the months
# that have MLS sales). Re-running after the early-2027 MLS refresh makes 2026 complete
# (ytd = FALSE) with no code change.

## 1. Setup ----
library(tidyverse)
source("_common.R")            # export_csv()
source("r/affordcalc.R")       # income_needed_for_price()

dir.create("data", showWarnings = FALSE, recursive = TRUE)

## 2. Inputs ----
loc_lookup <- tribble(
  ~county,          ~locality,
  "Chesterfield",   "Chesterfield",
  "Hanover",        "Hanover",
  "Henrico",        "Henrico",
  "Richmond City",  "Richmond city",
  "PHA Primary",    "Core localities"
)

price_annual <- read_rds("data/mls_stats_annual.rds") |>
  filter(new_resale == "All", as.character(county) %in% loc_lookup$county) |>
  mutate(county = as.character(county)) |>
  select(county, year, n_sales, n_months, price = med_sales_price)

last_mls_month <- max(read_rds("data/mls_stats.rds")$month)

# PMMS months after the last MLS month are dropped so a partial year's rate lines up
# with its sales
rate_annual <- read_rds("data/fred.rds") |>
  filter(month <= last_mls_month) |>
  mutate(year = year(month)) |>
  summarise(rate = mean(rate), rate_months = n(), .by = year)

## 3. Income needed ----
own_income_needed <- price_annual |>
  inner_join(rate_annual, by = "year") |>
  filter(n_months == rate_months, n_months == 12 | year == max(year)) |>
  left_join(loc_lookup, by = "county") |>
  mutate(
    price = round(price, -2),
    income_needed = income_needed_for_price(price, rate),
    months = n_months,
    ytd = n_months < 12
  ) |>
  select(locality, year, months, ytd, n_sales, price, rate, income_needed) |>
  arrange(year, locality)

## 4. Write output ----
write_rds(own_income_needed, "data/own_income_needed.rds")
export_csv(own_income_needed, "mls_own_income_needed")   # mls_ prefix: gitignored
message("Wrote data/own_income_needed.rds + data-out/mls_own_income_needed.csv")

## 5. Validate ----
d <- read_rds("data/own_income_needed.rds")
yrs <- sort(unique(d$year))

stopifnot(
  "no rows"                  = nrow(d) > 0,
  "missing localities"       = setequal(d$locality, loc_lookup$locality),
  "years not contiguous"     = all(diff(yrs) == 1),
  "series starts after 2020" = min(yrs) == 2020,
  "every locality-year once" = nrow(d) == length(yrs) * nrow(loc_lookup),
  "NA in key columns"        = !anyNA(d[c("price", "rate", "income_needed")]),
  "implausible rate"         = all(between(d$rate, 1, 12))
)

# Annual price must sit within the range of that year's monthly medians
monthly <- read_rds("data/mls_stats.rds") |>
  filter(new_resale == "All", as.character(county) %in% loc_lookup$county) |>
  mutate(county = as.character(county), year = year(month)) |>
  summarise(lo = min(med_sales_price, na.rm = TRUE),
            hi = max(med_sales_price, na.rm = TRUE), .by = c(county, year))
chk <- d |>
  left_join(loc_lookup, by = "locality") |>
  left_join(monthly, by = c("county", "year"))
stopifnot("annual price outside monthly range" = all(chk$price >= round(chk$lo, -2) &
                                                      chk$price <= round(chk$hi, -2)))

# Log for LOG.md (never a stopifnot gate)
message("\n--- Income needed to buy median home, by year ---")
print(d |> mutate(income_needed = round(income_needed, -2)) |>
        select(locality, year, price, rate, income_needed) |>
        pivot_wider(names_from = year, values_from = income_needed, id_cols = locality),
      width = Inf)
chg <- d |>
  filter(year %in% c(2022, max(year[!ytd]))) |>
  summarise(pct_chg = 100 * (income_needed[year == max(year[!ytd])] / income_needed[year == 2022] - 1),
            .by = locality)
message("\nIncome needed, 2022 to ", max(d$year[!d$ytd]), " (% change):")
print(chg |> mutate(pct_chg = round(pct_chg, 1)))
message("own_income_needed.R validation passed.")
