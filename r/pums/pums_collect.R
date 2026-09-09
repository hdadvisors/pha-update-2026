# pums_collect.R ----
# What:   Downloads ACS PUMS housing and person records for Virginia, then filters to the
#         Richmond-area PUMAs (`puma_region`). Two analysis pulls (main + vacant supplement)
#         are joined before the filter; a third pull retrieves replicate weights. All three
#         are cached; re-running skips a completed download unless PUMS_REFETCH=1 is set.
# Source: tidycensus::get_pums(), ACS 2020-2024 5-year PUMS, state = "VA".
# Note:   tidycensus has no PUMA-level filter argument for get_pums() — the whole state
#         comes down and PUMA is filtered after.
# Note:   RNTP (contract rent) and VACS (vacancy status) support the rental gap. VACS
#         identifies which TEN == "b" records are vacant units offered for rent. RNTP is
#         contract rent on both sides — rent asked on a vacant unit, rent paid on an
#         occupied rented unit — which is what makes a contract-to-contract comparison
#         possible. VACS is housing-only and must stay out of the main call; see Section 4.
# Note:   BDSP (bedrooms) is requested in BOTH calls. The main call covers occupied units;
#         the supplement covers vacant ones, which otherwise carry NA. pums_gap.R needs it
#         on both sides to set a bedroom-based generic household size.
# Output: data/pums_raw.rds  (analysis variables, Richmond-area PUMAs)
#         data/pums_wgt.rds  (WGTP1-80 + PWGTP1-80 replicate weights, same rows)
#         data/pums_vars.rds (the requested variable vector, consumed by pums_labels.R)
# No CSV: raw microdata is not exported to data-out/. export_csv() pairs live on the
#         aggregated outputs downstream (pums_ami.R, pums_gap.R).

## 1. Setup ----

library(tidyverse)
library(tidycensus)
source("_common.R") # puma_region, puma_core3, puma_locality

# .Renviron fallback
if (Sys.getenv("CENSUS_API_KEY") == "") {
  renviron_path <- file.path(Sys.getenv("USERPROFILE"), "Documents", ".Renviron")
  if (file.exists(renviron_path)) readRenviron(renviron_path)
}

message("CENSUS_API_KEY present: ", Sys.getenv("CENSUS_API_KEY") != "")
stopifnot(Sys.getenv("CENSUS_API_KEY") != "")

dir.create("data", showWarnings = FALSE, recursive = TRUE)

pums_year <- 2024 # 2020-2024 ACS 5-year PUMS
refetch <- Sys.getenv("PUMS_REFETCH") == "1"

## 2. Variable sets ----
# Note: adding a variable later means re-running the whole state download.
# Two groups mirror PUMS's own record-type split: housing (H) and person (P).

# Housing record variables
vars_housing <- c(
  "PUMA", # PUMA (2020 definition; the 2020-2024 sample has no PUMA10/PUMA20 split)
  "NP", # Number of persons in household
  # A 5-year PUMS file mixes five survey years of dollars: HINCP, GRNTP, and SMOCP are
  # each reported in the dollars of that record's own survey year. These two factors put
  # them all in 2024 dollars, and they are the only thing in the file that encodes which
  # year a record came from. Without them, AMI banding against the FY2026 income limits
  # pushes early-year households into lower bands.
  "ADJINC", # Income adjustment factor (income variables -> 2024 dollars)
  "ADJHSG", # Housing cost adjustment factor (GRNTP, SMOCP -> 2024 dollars)
  "BDSP", # Number of bedrooms
  "BLD", # Units in structure
  "FS", # SNAP status
  "TEN", # Tenure
  "YRBLT", # When structure first built
  "FINCP", # Family income
  "GRNTP", # Gross rent
  "GRPIP", # Gross rent as a percentage of household income
  "HHLDRHISP", # Householder Hispanic origin
  "HHLDRRAC1P", # Householder race
  "HHT2", # Household/family type (includes cohabiting)
  "HINCP", # Household income
  "MULTG", # Multigenerational household
  "MV", # When moved into home
  "NOC", # Number of own children
  "OCPIP", # Selected monthly owner costs as a percentage of household income
  "SMOCP", # Selected monthly owner costs
  "WIF", # Workers in family
  "RNTP", # Monthly contract rent (occupied: rent paid; vacant-for-rent: rent asked)
  "VACS" # Vacancy status (identifies the for-rent subset of TEN == "b" records)
)

# Person record variables
vars_person <- c(
  "AGEP", # Age
  "COW", # Class of worker
  "HINS3", # Medicare
  "HINS4", # Medicaid
  "INTP", # Interest, dividends, and net rental income
  "JWMNP", # Travel time to work
  "JWRIP", # Carpool status
  "JWTRNS", # Means of transportation to work
  "OIP", # All other income
  "PAP", # Public assistance income
  "RELSHIPP", # Relationship to householder
  "RETP", # Retirement income
  "SCHL", # Educational attainment
  "SEMP", # Self-employment income
  "SEX", # Sex
  "SSIP", # Supplemental Security Income amount
  "SSP", # Social Security amount
  "WAGP", # Wages or salary income
  "WKL", # When last worked
  "DIS", # Disability
  "ESR", # Employment status recode
  "NAICSP", # NAICS industry recode
  "POWPUMA", # Place of work PUMA
  "POWSP", # Place of work state
  "SOCP" # SOC occupation code
)

pums_vars_all <- c(vars_housing, vars_person)

message("Variables requested: ", length(pums_vars_all))

## 3. Pre-flight variable check ----
# Validate every name against the PUMS data dictionary BEFORE the download, so one run
# reports every bad name instead of failing on the first. Skipped if the pinned
# tidycensus dictionary has no rows for this vintage.

pums_dict <- pums_variables |>
  filter(year == pums_year, survey == "acs5")

if (nrow(pums_dict) == 0) {
  message(
    "No pums_variables rows for ", pums_year, " acs5 — skipping the pre-flight check."
  )
} else {
  missing_vars <- setdiff(pums_vars_all, unique(pums_dict$var_code))
  if (length(missing_vars) > 0) {
    stop(
      "Variables absent from the ", pums_year, " acs5 PUMS dictionary: ",
      paste(missing_vars, collapse = ", ")
    )
  }
  message("Pre-flight check passed: all ", length(pums_vars_all), " variables exist.")
}

write_rds(pums_vars_all, "data/pums_vars.rds")

## 4. Pull analysis variables ----
# Two calls: a main call for all housing and person variables except VACS, and a small
# supplement call that retrieves the vacant-unit rows with RNTP, VACS, and BDSP.
#
# The real bug (found by reading tidycensus 1.8.1 source, R/pums.R and R/load_data.R):
# get_pums()'s `if (return_vacant) variables <- c(variables, "VACS")` unconditionally
# appends "VACS", with no check for whether it's already in `variables`. Passing
# `return_vacant = TRUE` alongside an explicit "VACS" in `variables` duplicates "VACS"
# in the query. The Census API then returns two identically named VACS columns;
# `as_tibble(dat, .name_repair = "minimal")` lets that through, and the very next step,
# `mutate(across(contains("WGTP"), as.numeric))`, fails with "Can't transform a data
# frame with duplicate names" — dplyr's duplicate-name guard fires on the whole data
# frame, not just the targeted WGTP columns, which is why the error names WGTP instead
# of the actual duplicate.
#
# The fix: don't pass return_vacant = TRUE at all. get_pums() has a second, independent
# check — `if ("VACS" %in% variables) return_vacant <- TRUE` — that runs after the
# duplicating append and fires whenever "VACS" is already in `variables`, regardless of
# the return_vacant argument. So listing "VACS" explicitly is enough; tidycensus infers
# return_vacant on its own, without ever duplicating it. Confirmed live: identical row
# counts (432,596 rows, 34,475 vacant, VACS populated for every vacant row) whether
# return_vacant is passed explicitly (with "VACS" omitted from `variables`, so no
# duplicate) or omitted entirely (with "VACS" left in `variables`, inferred instead).
#
# Only VACS is held out of the main call. RNTP stays in it, because an occupied rented
# record carries a real contract rent and pums_gap.R compares it against the vacant
# side's asking rent. RNTP triggers no return_vacant inference — that check reads VACS
# alone — so it is safe in a batched list.
#
# Batching: vars_main is 48 variables, so get_pums() splits it into batch 1 (vars 1-45,
# 23 housing + 22 person) and batch 2 (vars 46-48, POWPUMA/POWSP/SOCP). Batch 2 is
# person-only, which is harmless here: the blank-error API failure documented in
# CLAUDE.md needs VACS in the list to set return_vacant for every batch, and VACS is
# absent. The prior 47-variable list already produced a person-only batch 2 and ran
# clean on 2026-09-09.
#
# The supplement is 5 variables, one batch, well under the threshold. anti_join keeps
# only the genuinely-vacant SERIALNOs (absent from the occupied/GQ main pull);
# bind_rows appends them with NA for all person columns automatically.

vars_main <- c(
  vars_housing[!vars_housing %in% "VACS"],
  vars_person
)

message("Main call variables: ", length(vars_main))

if (file.exists("data/pums_raw.rds") && !refetch) {
  message("data/pums_raw.rds exists — skipping the pull (set PUMS_REFETCH=1 to force).")
  pums_raw <- read_rds("data/pums_raw.rds")
} else {
  message("Pulling PUMS main variables for VA (this takes several minutes)...")
  pums_main <- get_pums(
    variables = vars_main,
    year = pums_year,
    state = "VA",
    survey = "acs5"
  )

  message("Pulling PUMS vacant-unit variables for VA (RNTP/VACS/BDSP)...")
  pums_vacant_supp <- get_pums(
    variables = c("PUMA", "TEN", "RNTP", "VACS", "BDSP"),
    year = pums_year,
    state = "VA",
    survey = "acs5"
  )

  vacant_only <- pums_vacant_supp |>
    filter(TEN == "b") |>
    anti_join(pums_main, by = "SERIALNO")

  pums_raw <- bind_rows(pums_main, vacant_only) |>
    filter(PUMA %in% puma_region)

  write_rds(pums_raw, "data/pums_raw.rds")
  message("Wrote data/pums_raw.rds")
}

message("pums_raw rows: ", nrow(pums_raw), " | columns: ", ncol(pums_raw))

## 5. Pull replicate weights ----
# Separate call with rep_weights = "both" — returns WGTP1-80 (housing) and PWGTP1-80
# (person). Kept apart from the variable pull so the wide weight columns do not have to
# be re-downloaded if the variable list changes. return_vacant = TRUE matches the Section
# 4 universe (occupied + GQ + vacant) so the nrow(pums_raw) == nrow(pums_wgt) structural
# check in Section 6 holds.

if (file.exists("data/pums_wgt.rds") && !refetch) {
  message("data/pums_wgt.rds exists — skipping the pull (set PUMS_REFETCH=1 to force).")
  pums_wgt <- read_rds("data/pums_wgt.rds")
} else {
  message("Pulling PUMS replicate weights for VA (this takes several minutes)...")
  pums_wgt <- get_pums(
    variables = "PUMA",
    year = pums_year,
    state = "VA",
    survey = "acs5",
    rep_weights = "both",
    return_vacant = TRUE
  ) |>
    filter(PUMA %in% puma_region)

  write_rds(pums_wgt, "data/pums_wgt.rds")
  message("Wrote data/pums_wgt.rds")
}

message("pums_wgt rows: ", nrow(pums_wgt), " | columns: ", ncol(pums_wgt))

## 6. Validate ----

# Structural checks only.
stopifnot(
  nrow(pums_raw) > 0,
  nrow(pums_wgt) > 0,
  # Both pulls cover the same record universe
  nrow(pums_raw) == nrow(pums_wgt),
  # Every requested variable survived the pull and bind
  all(pums_vars_all %in% names(pums_raw)),
  # get_pums() identifiers and default weights are present
  all(c("SERIALNO", "SPORDER", "WGTP", "PWGTP") %in% names(pums_raw)),
  # Dollar-adjustment factors arrived and cover more than one survey year, which is what
  # a 5-year file must look like. A single distinct ADJINC means a 1-year file.
  n_distinct(pums_raw$ADJINC) > 1,
  n_distinct(pums_raw$ADJHSG) > 1,
  # All 80 housing + 80 person replicate weights arrived
  sum(str_detect(names(pums_wgt), "^WGTP\\d+$")) == 80,
  sum(str_detect(names(pums_wgt), "^PWGTP\\d+$")) == 80,
  # Every PUMA in the region set is represented, and nothing outside it leaked in
  setequal(unique(pums_raw$PUMA), puma_region),
  all(puma_core3 %in% unique(pums_raw$PUMA))
)

# Record counts by PUMA and locality tiling, for the session log.
message("\nPerson records by PUMA:")
pums_raw |>
  count(PUMA, name = "persons") |>
  mutate(locality = coalesce(puma_locality[PUMA], "Mixed outer PUMA")) |>
  arrange(PUMA) |>
  as.data.frame() |>
  print(row.names = FALSE)

# SPORDER and PWGTP are person-record fields; the vacant supplement is a housing-only
# pull, so vacant rows carry NA for both after bind_rows(). na.rm = TRUE below excludes
# them from person/household counts, which is correct — a vacant unit has no household.
message("\nHousehold records (SPORDER == 1): ", sum(pums_raw$SPORDER == 1, na.rm = TRUE))
message("Vacant / group-quarters records (TEN == 'b'): ", sum(pums_raw$TEN == "b"))

# Weighted totals as an order-of-magnitude sanity read.
message(
  "\nWeighted persons (core-3): ",
  format(sum(pums_raw$PWGTP[pums_raw$PUMA %in% puma_core3], na.rm = TRUE), big.mark = ",")
)
message(
  "Weighted households (core-3): ",
  format(
    sum(
      pums_raw$WGTP[pums_raw$SPORDER == 1 & pums_raw$PUMA %in% puma_core3],
      na.rm = TRUE
    ),
    big.mark = ","
  )
)

message("\npums_collect.R validation passed.")
