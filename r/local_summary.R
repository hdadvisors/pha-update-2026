# local_summary.R ----
# What:   One wide table that holds every headline number on the local summary
#         pages: one row per locality plus a Region row (sums or MLS/CoStar
#         regional series; medians are never summed). Also carries per-locality
#         page config (gap method, rent source, assisted-housing flag) and the
#         three PDF key takeaways. Replaces local_summary_stats_scratch.csv.
# Source: Cached data/*.rds only; no API calls. The print fact sheets
#         (pdf/2026_pha_local_summaries.pdf) are the source of truth for display
#         figures; the validation block compares every number to them.
# Scope:  8 rr localities + Region. Ashland is deferred until its page is built.
# Inputs: mls_stats, mls_transactions, costar_rental, acs_tenure, acs_burden,
#         acs_income, acs_local_extra, acs_demographics, acs_stock, bps, psh,
#         fred, pums_gap_sheet, fact_sheet_chas
# Output: data/local_summary.rds  (+ data-out/local_summary.csv)

## 1. Setup ----
library(tidyverse)
source("_common.R")        # rr; export_csv()
source("r/affordcalc.R")   # income_needed_for_price(), income_needed_for_rent()

stopifnot(file.exists(
  "data/mls_stats.rds", "data/mls_transactions.rds", "data/costar_rental.rds",
  "data/acs_tenure.rds", "data/acs_burden.rds", "data/acs_income.rds",
  "data/acs_local_extra.rds", "data/acs_demographics.rds", "data/acs_stock.rds",
  "data/bps.rds", "data/psh.rds", "data/fred.rds",
  "data/pums_gap_sheet.rds", "data/fact_sheet_chas.rds"
))

## 2. Locality config and PDF takeaways ----
loc_ref <- tribble(
  ~geoid,  ~short_name,     ~display_name,         ~group,      ~mls_county,           ~costar_locality, ~gap_method, ~rent_source, ~show_assisted,
  "51760", "Richmond",      "City of Richmond",    "primary",   "Richmond City",       "Richmond City",  "pums",      "costar",     TRUE,
  "51041", "Chesterfield",  "Chesterfield County", "primary",   "Chesterfield",        "Chesterfield",   "pums",      "costar",     TRUE,
  "51087", "Henrico",       "Henrico County",      "primary",   "Henrico",             "Henrico",        "pums",      "costar",     TRUE,
  "51085", "Hanover",       "Hanover County",      "primary",   "Hanover",             "Hanover",        "chas",      "costar",     TRUE,
  "51127", "New Kent",      "New Kent County",     "secondary", "New Kent",            "New Kent",       "chas",      "acs",        FALSE,
  "51036", "Charles City",  "Charles City County", "secondary", "Charles City County", "Charles City",    "chas",      "acs",        FALSE,
  "51075", "Goochland",     "Goochland County",    "secondary", "Goochland",           "Goochland",      "chas",      "acs",        FALSE,
  "51145", "Powhatan",      "Powhatan County",     "secondary", "Powhatan",            "Powhatan",       "chas",      "acs",        FALSE
)
stopifnot(setequal(loc_ref$geoid, rr))

# Key takeaways, transcribed verbatim from the PDF. Edit here only.
takeaways <- tribble(
  ~geoid, ~takeaway_1, ~takeaway_2, ~takeaway_3, ~gap_ratio_text,
  "51760",
  "Even with growing incomes, most renters still cannot afford to buy their first home in the city.",
  "New apartments have helped slow rent growth since 2022, but there is still a significant shortage of lower-cost units.",
  "Over half of very low-income renters spend 50% or more of their paycheck on housing.",
  "4 in 5",
  "51041",
  "Home prices have grown faster than incomes, widening the gap for first-time buyers.",
  "New apartment construction has not kept up with demand, keeping rent increases elevated.",
  "Most very low-income renters are cost-burdened, with many spending 50% of their paycheck or more on basic housing costs.",
  "8 in 9",
  "51087",
  "Home price growth continues to outpace income growth, moving homeownership further out of reach.",
  "Significant amounts of new multifamily supply are helping meet demand, but rents still rose nearly 30% since 2020.",
  "Most very low-income renters are cost-burdened. Thousands face a gap between what they can afford and what they pay.",
  "6 in 7",
  "51085",
  "The average price to buy a home in the county is approaching half a million dollars.",
  "More than half of all very low-income households—including homeowners and renters—are cost-burdened.",
  "New residential development is primarily single-family homes, limiting options for renters.",
  "3 in 5",
  "51127",
  "Rents have climbed faster than home prices since 2020, yet a household needs more than twice the income to buy than to rent.",
  "Nearly all new construction has been single-family homes, leaving almost no new options for renters or smaller households.",
  "Two in three very low-income households spend more than they can afford on housing.",
  "2 in 3",
  "51036",
  "Increasing demand for housing has driven up prices, especially since very few new homes have been built since 2020.",
  "Average rents remain affordable relative to the region, but have risen over 30%.",
  "Most households with very low incomes spend more than 30% of their income on basic housing costs.",
  "Over half",
  "51075",
  "Goochland has the highest sales price for homes in the region. Buyers now need incomes above $200,000 to purchase the median-priced home.",
  "Several previously-approved apartment projects have come online since 2020, but no additional multifamily units have been permitted since then.",
  "Most households with very low incomes spend more than 30% of their income on basic housing costs.",
  "Over half",
  "51145",
  "Home prices have nearly doubled since 2020—the largest growth of any locality in the region.",
  "Demand for new rentals continues to be low. Average rents remain steady and are relatively affordable compared to the region.",
  "Current residents with very low incomes still struggle to pay for housing. Well over half of these households are cost-burdened.",
  "3 in 5"
)

## 3. Market: price, rent, sales activity ----
mls <- read_rds("data/mls_stats.rds") |>
  filter(new_resale == "All", month %in% as.Date(c("2020-06-01", "2026-06-01"))) |>
  mutate(county = as.character(county), year = year(month)) |>
  select(county, year, price = med_sales_price) |>
  pivot_wider(names_from = year, values_from = price, names_prefix = "price_") |>
  # Fact-sheet display basis: prices to the nearest $100, rents to the nearest
  # dollar, so derived incomes and changes tie to the printed figures.
  mutate(across(c(price_2020, price_2026), \(x) round(x, -2))) |>
  mutate(price_chg = price_2026 / price_2020 - 1)

costar <- read_rds("data/costar_rental.rds") |>
  filter(period %in% c("2020 Q2", "2026 Q2")) |>
  mutate(year = str_sub(period, 1, 4)) |>
  select(locality, year, units, ask_rent, vac_pct) |>
  pivot_wider(names_from = year, values_from = c(units, ask_rent, vac_pct)) |>
  mutate(across(starts_with("ask_rent_"), round), costar_chg = ask_rent_2026 / ask_rent_2020 - 1)

acs_rent <- read_rds("data/acs_local_extra.rds")$gross_rent |>
  filter(year %in% c(2020, 2024)) |>
  select(geoid, year, estimate) |>
  pivot_wider(names_from = year, values_from = estimate, names_prefix = "acs_rent_") |>
  mutate(acs_rent_chg = acs_rent_2024 / acs_rent_2020 - 1)

# Sales activity, trailing 12 months to June 2026, from transaction records.
cash_pattern <- regex("^cash", ignore_case = TRUE)
tx <- read_rds("data/mls_transactions.rds") |>
  filter(sales_date >= as.Date("2025-07-01"), sales_date <= as.Date("2026-06-30"),
         county %in% loc_ref$mls_county) |>
  mutate(is_cash = str_detect(sold_terms, cash_pattern))
sales_fn <- \(df) summarise(
  df,
  sales_n = n(),
  sales_med_dom = median(days_on_market, na.rm = TRUE),
  sales_pct_7d = mean(days_on_market <= 7, na.rm = TRUE),
  sales_pct_cash = mean(is_cash, na.rm = TRUE),
  sales_pct_new = mean(new_resale == "New", na.rm = TRUE)
)
sales <- bind_rows(
  tx |> nest_by(county) |> reframe(sales_fn(data)) |> rename(mls_county = county),
  sales_fn(tx) |> mutate(mls_county = "Richmond Region")
)

## 4. Growth: households and permits ----
tenure <- read_rds("data/acs_tenure.rds") |>
  filter(geoid %in% rr, year %in% c(2019, 2024))
hh <- tenure |>
  filter(tenure == "Total") |>
  select(geoid, year, estimate) |>
  pivot_wider(names_from = year, values_from = estimate, names_prefix = "hh_") |>
  mutate(hh_added = hh_2024 - hh_2019)
renter_share <- tenure |>
  filter(tenure == "Renter", year == 2024) |>
  select(geoid, renter_n = estimate)

permits <- read_rds("data/bps.rds") |>
  filter(geoid %in% rr, year %in% 2020:2025) |>
  summarise(units = sum(units), .by = c(geoid, structure)) |>
  pivot_wider(names_from = structure, values_from = units) |>
  rename(permits_sf = `Single-family`, permits_mf = Multifamily)

## 5. Cost burden, 2024 ----
burden <- read_rds("data/acs_burden.rds") |>
  filter(geoid %in% rr, year == 2024, burden != "Not computed") |>
  mutate(tenure = str_to_lower(tenure)) |>
  summarise(
    cb  = sum(estimate[burden %in% c("Cost-burdened", "Severely cost-burdened")]) / sum(estimate),
    sev = sum(estimate[burden == "Severely cost-burdened"]) / sum(estimate),
    sev_n = sum(estimate[burden == "Severely cost-burdened"]),
    .by = c(geoid, tenure)
  ) |>
  pivot_wider(names_from = tenure, values_from = c(cb, sev, sev_n)) |>
  rename(owner_cb = cb_owner, renter_cb = cb_renter,
         owner_sev = sev_owner, renter_sev = sev_renter,
         renter_sev_n = sev_n_renter) |>
  select(-sev_n_owner)

# Region burden: pooled counts across the eight localities.
burden_region <- read_rds("data/acs_burden.rds") |>
  filter(geoid %in% rr, year == 2024, burden != "Not computed") |>
  mutate(tenure = str_to_lower(tenure)) |>
  summarise(
    cb  = sum(estimate[burden %in% c("Cost-burdened", "Severely cost-burdened")]) / sum(estimate),
    sev = sum(estimate[burden == "Severely cost-burdened"]) / sum(estimate),
    sev_n = sum(estimate[burden == "Severely cost-burdened"]),
    .by = tenure
  ) |>
  pivot_wider(names_from = tenure, values_from = c(cb, sev, sev_n)) |>
  transmute(geoid = "region", owner_cb = cb_owner, renter_cb = cb_renter,
            owner_sev = sev_owner, renter_sev = sev_renter, renter_sev_n = sev_n_renter)

## 6. Incomes ----
inc <- read_rds("data/acs_income.rds") |>
  filter(table == "B19013", geoid %in% rr, year %in% c(2019, 2024)) |>
  select(geoid, year, estimate) |>
  pivot_wider(names_from = year, values_from = estimate, names_prefix = "income_") |>
  mutate(income_chg = income_2024 / income_2019 - 1)
renter_inc <- read_rds("data/acs_local_extra.rds")$income_tenure |>
  filter(year == 2024, tenure == "Renter") |>
  select(geoid, renter_income = estimate)

## 7. Demographic profile and stock (2024) ----
demo <- read_rds("data/acs_demographics.rds") |> filter(geoid %in% rr)
dv <- \(v) demo |> filter(variable == v) |> select(geoid, !!v := estimate)
profile <- reduce(
  map(c("B11001_001", "B11001_002", "B11001_008", "B11007_002", "B01001_001",
        sprintf("B01001_%03d", c(3:6, 27:30, 20:25, 44:49))), dv),
  left_join, by = "geoid"
) |>
  mutate(
    pop_total  = B01001_001,
    pop_u18    = rowSums(pick(B01001_003, B01001_004, B01001_005, B01001_006,
                              B01001_027, B01001_028, B01001_029, B01001_030)),
    pop_65     = rowSums(pick(B01001_020, B01001_021, B01001_022, B01001_023, B01001_024, B01001_025,
                              B01001_044, B01001_045, B01001_046, B01001_047, B01001_048, B01001_049)),
    hh_family  = B11001_002, hh_alone = B11001_008, hh_65 = B11007_002
  ) |>
  select(geoid, pop_total, pop_u18, pop_65, hh_family, hh_alone, hh_65)
hh_size <- demo |>
  filter(variable == "B25010_001") |>
  select(geoid, hh_size = estimate)

stock <- read_rds("data/acs_stock.rds") |> filter(geoid %in% rr)
sv <- \(vars) stock |> filter(variable %in% vars) |> summarise(n = sum(estimate), .by = geoid)
stock_wide <- list(
  stock_total   = sv("B25024_001"),
  stock_sf_det  = sv("B25024_002"),
  stock_sf_att  = sv("B25024_003"),
  stock_2_19    = sv(sprintf("B25024_%03d", 4:7)),
  stock_20plus  = sv(sprintf("B25024_%03d", 8:9)),
  stock_new2020 = sv("B25034_002"),
  stock_pre1970 = sv(sprintf("B25034_%03d", 8:11))
) |>
  imap(\(d, nm) rename(d, !!nm := n)) |>
  reduce(left_join, by = "geoid")

## 8. Assisted housing (HUD, latest year) ----
psh <- read_rds("data/psh.rds")
hud <- psh |>
  filter(year == max(year), program_label == "Summary of All HUD Programs", geoid %in% rr) |>
  select(geoid, hud_units = total_units)

## 9. Assemble locality rows ----
rate_now <- read_rds("data/fred.rds") |> slice_max(month, n = 1) |> pull(rate)
message("PMMS rate used for income-to-buy: ", rate_now)

loc <- loc_ref |>
  left_join(takeaways, by = "geoid") |>
  left_join(mls, by = c("mls_county" = "county")) |>
  left_join(sales, by = "mls_county") |>
  left_join(costar, by = c("costar_locality" = "locality")) |>
  left_join(acs_rent, by = "geoid") |>
  left_join(hh, by = "geoid") |>
  left_join(renter_share, by = "geoid") |>
  left_join(permits, by = "geoid") |>
  left_join(burden, by = "geoid") |>
  left_join(inc, by = "geoid") |>
  left_join(renter_inc, by = "geoid") |>
  left_join(profile, by = "geoid") |>
  left_join(hh_size, by = "geoid") |>
  left_join(stock_wide, by = "geoid") |>
  left_join(hud, by = "geoid") |>
  mutate(
    rent_current = if_else(rent_source == "costar", ask_rent_2026, acs_rent_2024),
    rent_base    = if_else(rent_source == "costar", ask_rent_2020, acs_rent_2020),
    rent_chg     = rent_current / rent_base - 1,
    rent_label   = if_else(rent_source == "costar",
                           "Average asking rent, Q2 2026", "Median gross rent, 2024")
  )

## 10. Region row ----
reg_mls <- mls |> filter(county == "Richmond Region")
reg_costar <- costar |> filter(locality == "Richmond region")
sum_loc <- \(col) sum(loc[[col]], na.rm = TRUE)

region <- tibble(
  geoid = "region", short_name = "Region", display_name = "Richmond region", group = "region",
  price_2020 = reg_mls$price_2020, price_2026 = reg_mls$price_2026, price_chg = reg_mls$price_chg,
  rent_current = reg_costar$ask_rent_2026, rent_base = reg_costar$ask_rent_2020,
  rent_chg = reg_costar$costar_chg, rent_label = "Average asking rent, Q2 2026",
  ask_rent_2020 = reg_costar$ask_rent_2020, ask_rent_2026 = reg_costar$ask_rent_2026,
  units_2020 = reg_costar$units_2020, units_2026 = reg_costar$units_2026,
  vac_pct_2020 = reg_costar$vac_pct_2020, vac_pct_2026 = reg_costar$vac_pct_2026,
  hh_2019 = sum_loc("hh_2019"), hh_2024 = sum_loc("hh_2024"), hh_added = sum_loc("hh_added"),
  renter_n = sum_loc("renter_n"),
  permits_sf = sum_loc("permits_sf"), permits_mf = sum_loc("permits_mf"),
  pop_total = sum_loc("pop_total"), pop_u18 = sum_loc("pop_u18"), pop_65 = sum_loc("pop_65"),
  hh_family = sum_loc("hh_family"), hh_alone = sum_loc("hh_alone"), hh_65 = sum_loc("hh_65"),
  hh_size = weighted.mean(loc$hh_size, loc$hh_2024),
  stock_total = sum_loc("stock_total"), stock_sf_det = sum_loc("stock_sf_det"),
  stock_sf_att = sum_loc("stock_sf_att"), stock_2_19 = sum_loc("stock_2_19"),
  stock_20plus = sum_loc("stock_20plus"), stock_new2020 = sum_loc("stock_new2020"),
  stock_pre1970 = sum_loc("stock_pre1970"), hud_units = sum_loc("hud_units")
) |>
  left_join(burden_region, by = "geoid") |>
  bind_cols(sales |> filter(mls_county == "Richmond Region") |> select(-mls_county))

out <- bind_rows(loc, region) |>
  mutate(
    renter_share = renter_n / hh_2024,
    share_alone = hh_alone / hh_2024,
    share_family = hh_family / hh_2024,
    share_hh_65 = hh_65 / hh_2024,
    share_u18 = pop_u18 / pop_total,
    share_pop_65 = pop_65 / pop_total,
    income_needed_rent = income_needed_for_rent(rent_current),
    income_needed_buy  = income_needed_for_price(price_2026, rate_now)
  )

## 11. Gap components ----
sheet <- read_rds("data/pums_gap_sheet.rds")
gap_pums <- sheet |>
  filter(short_name != "Core-3 total") |>
  transmute(
    short_name, gap_need = need, gap_already = occupied_below,
    gap_higher = occupied_higher, gap_not_built = not_built,
    gap_pay_affordable = pay_affordable, gap_burd_mismatch = burdened_mismatch,
    gap_burd_shortage = burdened_shortage, gap_total = gap, gap_netted = FALSE
  )
core3_shortage <- sheet |> filter(short_name == "Core-3 total") |> pull(shortage)

# CHAS: mirror the PDF. When "needed but not built" is not positive, drop it and
# show higher-income occupancy as need - already affordable, so it equals the gap.
gap_chas <- read_rds("data/fact_sheet_chas.rds") |>
  filter(geoid %in% rr) |>
  transmute(
    geoid, gap_need = need_total, gap_already = already_affordable_total,
    gap_netted = needed_total <= 0,
    gap_higher = if_else(gap_netted, need_total - already_affordable_total, occupied_higher_income_total),
    gap_not_built = if_else(gap_netted, NA_real_, needed_total),
    gap_total = gap_total,
    gap_owner = gap_owner, gap_renter = gap_renter,
    gap_cb_rate = cost_burden_rate_total
  )

out <- out |>
  left_join(gap_pums, by = "short_name") |>
  left_join(gap_chas, by = "geoid", suffix = c("", ".chas")) |>
  mutate(
    across(c(gap_need, gap_already, gap_higher, gap_not_built, gap_total, gap_netted),
           \(x) coalesce(x, get(paste0(cur_column(), ".chas"))), .names = "{.col}"),
    core3_shortage = if_else(gap_method == "pums", core3_shortage, NA_real_),
    shortage_share_core3 = gap_burd_shortage / core3_shortage
  ) |>
  select(-ends_with(".chas")) |>
  mutate(gap_share = gap_total / gap_need)

## 12. Write output ----
write_rds(out, "data/local_summary.rds")
export_csv(out |> select(-starts_with("takeaway_")), "local_summary")
message("Wrote data/local_summary.rds + data-out/local_summary.csv")

## 13. Validate ----
d <- read_rds("data/local_summary.rds")
stopifnot(
  nrow(d) == 9,
  setequal(d$geoid, c(rr, "region")),
  # supply components sum to need (PUMS and non-netted CHAS rows)
  all(abs(d$gap_already + d$gap_higher + coalesce(d$gap_not_built, 0) - d$gap_need)[!is.na(d$gap_need)] < 1),
  # outcome components sum to the gap on PUMS rows
  all(abs(d$gap_burd_mismatch + d$gap_burd_shortage - d$gap_total)[d$gap_method %in% "pums"] < 1)
)
# No all-NA column. Gap columns are NA on the Region row by design, and the
# CHAS-only / PUMS-only columns are NA on the other method's rows.
all_na <- names(d)[map_lgl(d, \(x) all(is.na(x)))]
stopifnot(length(all_na) == 0)

# PDF benchmark comparison (fact-sheet figures, typos corrected). Logged, not gated.
pdf <- tribble(
  ~short_name, ~price, ~price_chg, ~rent, ~rent_chg, ~hh_added, ~sf, ~mf, ~own_cb, ~rent_cb, ~inc_rent, ~inc_buy, ~need, ~gap,
  "Richmond",     460000, 0.70, 1478, 0.21, 14020,  2388, 9855, 0.26, 0.52, 59120, 134500, 25091, 20210,
  "Chesterfield", 440000, 0.54, 1708, 0.31, 15184, 11104, 6771, 0.20, 0.52, 68320, 128900, 11003,  9733,
  "Henrico",      418900, 0.52, 1616, 0.29,  8901,  4714, 8670, 0.19, 0.52, 64640, 122900, 17715, 15246,
  "Hanover",      485000, 0.50, 1610, 0.39,  3701,  3156,  326, 0.16, 0.45, 64400, 141440,  6725,  4365,
  "New Kent",     520000, 0.58, 1721, 0.62,  1302,  2182,   39, 0.17, 0.39, 68840, 151260,  1435,  1026,
  "Charles City", 320000, 0.45, 1099, 0.31,    15,   140,    0, 0.20, 0.44, 43960,  95142,   810,   221,
  "Goochland",    697500, 0.80, 1614, 0.43,  1836,  1883,    0, 0.17, 0.34, 64560, 201100,  1615,   931,
  "Powhatan",     635000, 0.98, 1168, 0.04,  1060,  1013,   12, 0.17, 0.44, 46720, 183524,  1520,   786
)
cmp <- d |>
  filter(geoid != "region") |>
  transmute(short_name, price = price_2026, price_chg, rent = rent_current, rent_chg,
            hh_added, sf = permits_sf, mf = permits_mf, own_cb = owner_cb, rent_cb = renter_cb,
            inc_rent = income_needed_rent, inc_buy = income_needed_buy,
            need = gap_need, gap = gap_total) |>
  pivot_longer(-short_name, names_to = "metric", values_to = "computed") |>
  left_join(pdf |> pivot_longer(-short_name, names_to = "metric", values_to = "pdf"),
            by = c("short_name", "metric")) |>
  mutate(
    diff = computed - pdf,
    tol = case_when(
      metric %in% c("price_chg", "rent_chg", "own_cb", "rent_cb") ~ 0.005,  # PDF rounds to whole percent
      metric == "inc_buy" ~ 500,
      TRUE ~ 0.5
    ),
    status = if_else(abs(diff) <= tol, "pass", "VARIANCE")
  )
message("PDF vs. computed: ", sum(cmp$status == "pass"), " of ", nrow(cmp), " pass")
print(cmp |> filter(status != "pass") |> arrange(short_name, metric), n = 100, width = Inf)
message("Income-to-buy at PMMS ", rate_now, "%: computed minus PDF ($)")
print(cmp |> filter(metric == "inc_buy") |> select(short_name, computed, pdf, diff), width = Inf)
message("local_summary.R validation passed.")
