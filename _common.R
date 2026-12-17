# _common.R — global setup sourced by every chapter and (optionally) by r/ scripts.
# Palettes, geography constants, caption helpers, reliability tiering, CSV export helper.
# One-way data flow: r/ scripts write data/*.rds; chapters read_rds() only, never call APIs.

# ---- Global knitr chunk options -------------------------------------------

knitr::opts_chunk$set(
  echo = FALSE,
  warning = FALSE,
  error = FALSE,
  message = FALSE,
  fig.show = "hold",
  fig.asp = 0.618,
  fig.align = "left"
)

# ---- Core packages --------------------------------------------------------

library(tidyverse)
library(scales)
library(kableExtra)
library(formattable)
library(hdatools) # theme_pha(), scale_fill_pha(), scale_color_pha(), add_zero_line()
library(ggtext)

# ---- Color palettes -------------------------------------------------------

# PHA brand hexes, read from hdatools rather than re-typed. pha_pal is a bare,
# unnamed vector -- safe only where color identity carries no meaning (e.g.
# assigning N distinct locality lines with no inherent order). Anywhere a chart
# depends on a *specific* hue (severity, before/after pairs, a color named in
# fig-alt text), look it up by name with pha_color() instead: position in
# pha_colors is not stable across hdatools releases (0.6.0 reordered it under
# the PHA rebrand, silently breaking every pha_pal[n] semantic reference).
pha_pal <- unname(pha_colors)

# Cost-burden fill scale (severe / cost-burdened / not), used across burden charts.
# Single warm hue family scaled by severity: Cost-burdened uses Orange, Severely
# cost-burdened the darker Orange Deep tint.
cb_pal <- c(
  "Severely cost-burdened" = unname(pha_color("Orange Deep")),
  "Cost-burdened" = unname(pha_color("Orange")),
  "Not cost-burdened" = "grey80"
)

# ---- Geography constants --------------------------------------------------
# County/city GEOIDs are standard FIPS (confirmed against the SOH deck's working code).
# Place + PUMA codes were resolved via tigris in Task 1 — never hardcoded from memory.

# Region: 8 localities in the PlanRVA / PHA planning area (regional analysis universe).
# Order matches the SOH deck's `rr` vector.
rr <- c(
  hanover = "51085",
  richmond = "51760",
  goochland = "51075",
  powhatan = "51145",
  henrico = "51087",
  new_kent = "51127",
  charles_city = "51036",
  chesterfield = "51041"
)

# Primary localities: the 4 core jurisdictions carrying the regional narrative.
pha <- c(
  hanover = "51085",
  richmond = "51760",
  henrico = "51087",
  chesterfield = "51041"
)

# Secondary localities: local summaries only (outer counties + Ashland town).
secondary <- c(
  charles_city = "51036",
  goochland = "51075",
  new_kent = "51127",
  powhatan = "51145"
)

# Ashland is a town (Census place, summary level 160) inside Hanover County.
# ACS scripts keep place-level (sumlev 160) pulls for Ashland (EXECUTION-PLAN §7).
ashland <- c(ashland = "5103368")

virginia <- "51"

# PUMS geographies (2020-vintage PUMAs, for 2020-2024 ACS PUMS).
# Core-3 is the regional PUMS default (EXECUTION-PLAN §7): Chesterfield, Henrico, and
# Richmond city each tile cleanly into whole PUMAs. Hanover cannot be isolated — it is
# split across two multi-county PUMAs (08501 east, 14501 west) — so it is excluded from
# regional PUMS estimates and only enters via the county-level ACS tables.
puma_core3 <- c(
  "04101",
  "04102",
  "04103", # Chesterfield County (E / Central / W)
  "08701",
  "08702", # Henrico County (S&E / W)
  "76001",
  "76002" # Richmond city (N&W / S&E)
)

# Full-region PUMA set: core-3 plus the two mixed outer PUMAs. Use only for region-wide
# totals where the extra counties are acceptable; note 08501 also includes King William.
puma_region <- c(
  puma_core3,
  "08501", # King William, New Kent, Charles City & Eastern Hanover Counties
  "14501" # Goochland, Powhatan & Western Hanover Counties
)

# PUMA -> locality label lookup for the clean-tiling core-3 (recode in PUMS prep).
puma_locality <- c(
  "04101" = "Chesterfield County",
  "04102" = "Chesterfield County",
  "04103" = "Chesterfield County",
  "08701" = "Henrico County",
  "08702" = "Henrico County",
  "76001" = "Richmond city",
  "76002" = "Richmond city"
)

# ---- Caption helpers ------------------------------------------------------
# Bold-markdown source lines for chart/table captions. Vintages default to this project's.

acs_cap <- function(table, year = "2020-2024") {
  paste0(
    "**Source:** U.S. Census Bureau, ",
    year,
    " American Community Survey 5-year estimates, Table ",
    table,
    "."
  )
}

pums_cap <- function(year = "2020-2024") {
  paste0(
    "**Source:** U.S. Census Bureau, ",
    year,
    " American Community Survey 5-year Public Use Microdata Sample (PUMS)."
  )
}

chas_cap <- function(table, year = "2018-2022") {
  paste0(
    "**Source:** HUD Comprehensive Housing Affordability Strategy (CHAS), ",
    year,
    " estimates, Table ",
    table,
    "."
  )
}

dec_cap <- function(years = "2000-2020") {
  paste0("**Source:** U.S. Census Bureau, Decennial Census, ", years, ".")
}

pep_cap <- function(vintage = 2025) {
  paste0(
    "**Source:** U.S. Census Bureau, Population Estimates Program, Vintage ",
    vintage,
    "."
  )
}

wc_cap <- function(release = 2025) {
  paste0(
    "**Source:** University of Virginia Weldon Cooper Center for Public Service, ",
    "Virginia Population Projections, ",
    release,
    " release."
  )
}

bps_cap <- function(years = "2000-2025") {
  paste0(
    "**Source:** U.S. Census Bureau, Building Permits Survey, ",
    years,
    " annual."
  )
}

mls_cap <- function(year_range = NULL) {
  base <- "**Source:** CVR MLS residential sales and listings data"
  if (!is.null(year_range)) {
    paste0(base, ", ", year_range, ".")
  } else {
    paste0(base, ".")
  }
}

costar_cap <- function() {
  "**Source:** CoStar multifamily market data, quarterly."
}

fmr_cap <- function(year = "FY2026") {
  paste0("**Source:** HUD Fair Market Rents and Small Area FMRs, ", year, ".")
}

ami_cap <- function(year = "FY2026") {
  paste0(
    "**Source:** HUD Section 8 Income Limits, ",
    year,
    "; 100/120% AMI derived from published MFI."
  )
}

nhpd_cap <- function() {
  "**Source:** National Housing Preservation Database (NHPD)."
}

# Subsidized housing / rental assistance sources (assistance.R consolidates these).
posh_cap <- function() {
  paste0(
    "**Source:** HUD Picture of Subsidized Households and Housing Choice Voucher ",
    "administrative data."
  )
}

lihtc_cap <- function() {
  "**Source:** Virginia Housing LIHTC award data (September 2025)."
}

# Assisted-rental universe: LIHTC from Virginia Housing, other programs from NHPD.
assisted_cap <- function() {
  paste0(
    "**Source:** Virginia Housing LIHTC award data (September 2025) for LIHTC; ",
    "National Housing Preservation Database (NHPD) for all other programs."
  )
}

# Wage affordability (OEWS only this cycle; QCEW omitted — EXECUTION-PLAN §7).
oews_cap <- function(year = 2025) {
  paste0(
    "**Source:** U.S. Bureau of Labor Statistics, Occupational Employment and Wage ",
    "Statistics (OEWS), ",
    year,
    ", Richmond MSA."
  )
}

pit_cap <- function() {
  paste0(
    "**Source:** HUD CoC PopSub reports (January 2020-2025) and Homeward summary graphics<br>",
    "(January 2026, July 2024-2026), Greater Richmond Continuum of Care ",
    "(single-night counts)."
  )
}

eviction_cap <- function() {
  "**Source:** Eviction filing records, general district courts, monthly."
}

vdoe_cap <- function() {
  paste0(
    "**Source:** Virginia Department of Education, McKinney-Vento homeless student ",
    "counts, by school division."
  )
}

cpi_cap <- function() {
  "Inflation-adjusted to the latest period using BLS CPI-U via FRED."
}

pmms_cap <- function() {
  "**Source:** Freddie Mac Primary Mortgage Market Survey (PMMS), 30-year fixed rate, via FRED."
}

# ---- Reliability tiering --------------------------------------------------
# High/Medium/Low from a 0-100 CV column (thresholds 15/30). The .rds frames store `cv`
# on a 0-100 scale; hdatools::add_reliability() expects a *_cv column on a 0-1 scale, so
# this thin wrapper avoids mislabeling small-geography (secondary-locality/Ashland) cells.
flag_reliability <- function(df, cv_col = cv) {
  df |>
    mutate(
      reliability = case_when(
        {{ cv_col }} <= 15 ~ "High",
        {{ cv_col }} <= 30 ~ "Medium",
        {{ cv_col }} > 30 ~ "Low",
        TRUE ~ NA_character_
      )
    )
}

# ---- Utilities ------------------------------------------------------------

# Apply str_wrap() to the levels of an (ordered) factor — for wrapping axis labels.
fct_wrap <- function(f, width) fct_relabel(f, ~ str_wrap(., width = width))

# gt table theme for the local summary pages (kbl() stays the style for regional chapters).
# Apply to a gt object: Noto Sans, thin navy top/bottom rules, tabular numbers, quiet
# row-group labels, and an optional markdown source note. Background and font color are
# inherited so the table follows the page theme. `source` takes a _common.R caption helper
# (e.g. acs_cap("B25003")).
gt_pha <- function(gt_tbl, source = NULL) {
  navy <- unname(pha_color("Navy"))
  muted <- "#5b6b72"
  out <- gt_tbl |>
    gt::tab_options(
      table.width = gt::pct(100),
      table.font.names = c("Noto Sans", "Segoe UI", "system-ui", "sans-serif"),
      table.font.size = gt::px(14),
      table.font.color = "#383c3d",
      table.background.color = "transparent",
      table.border.top.style = "solid",
      table.border.top.width = gt::px(2),
      table.border.top.color = navy,
      table.border.bottom.style = "solid",
      table.border.bottom.width = gt::px(2),
      table.border.bottom.color = navy,
      column_labels.font.size = gt::px(12),
      column_labels.font.weight = "600",
      column_labels.background.color = "transparent",
      column_labels.border.top.style = "none",
      column_labels.border.bottom.width = gt::px(2),
      column_labels.border.bottom.color = navy,
      row_group.font.size = gt::px(11),
      row_group.font.weight = "600",
      row_group.background.color = "transparent",
      row_group.border.top.style = "none",
      row_group.border.bottom.style = "none",
      table_body.hlines.color = "#dde5e8",
      table_body.border.bottom.color = navy,
      data_row.padding = gt::px(6),
      source_notes.font.size = gt::px(12),
      source_notes.padding = gt::px(6)
    ) |>
    gt::tab_style(
      style = gt::cell_text(color = muted, transform = "uppercase"),
      locations = gt::cells_row_groups()
    ) |>
    gt::tab_style(
      style = gt::cell_text(color = muted),
      locations = gt::cells_column_labels()
    ) |>
    gt::tab_style(
      style = gt::cell_text(align = "left"),
      locations = gt::cells_source_notes()
    ) |>
    gt::opt_css(
      css = ".gt_table, .gt_table td, .gt_table th { font-variant-numeric: tabular-nums; }",
      add = TRUE
    )
  if (!is.null(source)) out <- gt::tab_source_note(out, gt::md(source))
  out
}

# Merge several caption-helper strings into one "**Sources:** a; b; c." line. One input stays
# singular. `width` (characters) inserts <br> breaks for ggplot captions, which do not auto-wrap;
# leave NULL for gt source notes, which wrap on their own.
combine_sources <- function(..., width = NULL) {
  x <- c(...) |> str_remove("^\\*\\*Sources?:\\*\\* ") |> str_remove("\\.$")
  out <- paste0("**", if (length(x) > 1) "Sources" else "Source", ":** ", paste(x, collapse = "; "), ".")
  if (!is.null(width)) out <- str_wrap(out, width) |> str_replace_all("\n", "<br>")
  out
}

# CSV export helper (EXECUTION-PLAN §4, §5). Write a tidy CSV to data-out/ alongside every
# write_rds(), so processed datasets are Azure/PowerBI-ready. Commit policy is enforced by
# .gitignore via filename, NOT here: name public-source exports plainly (e.g. "acs_tenure");
# name MLS/CoStar-derived exports with an "mls_"/"costar_" prefix so .gitignore keeps them
# out of the public repo (delivered to PHA privately). Returns the path invisibly.
export_csv <- function(df, name) {
  dir.create("data-out", showWarnings = FALSE, recursive = TRUE)
  path <- file.path("data-out", paste0(name, ".csv"))
  readr::write_csv(df, path)
  invisible(path)
}

# ---- Plot rendering options ----------------------------------------------

if (knitr::is_html_output()) {
  knitr::opts_chunk$set(out.width = "100%")
} else {
  knitr::opts_chunk$set(dpi = 150)
}
