# pit_homeless.R ----
# What:   Transcribed Point-in-Time (PIT) homeless person counts for the Greater Richmond
#         CoC (VA-500): January 2020-2026 and July 2024-2026. Feeds burden.qmd's homelessness
#         figure, updating the 2022 Framework's 2019/2021 pit_count series
#         (data/baseline_2022.rds). This is a DATA DROP, not a computation: every value below
#         is typed in as an R literal -- the same approach as baseline.R, chosen because the
#         pinned renv library has no PDF text-extraction package (pdftools) installed.
# Source: January 2020-2025: "Total Homeless Persons" row of each year's HUD CoC Program
#         PopSub report, data/raw/coc/CoC_PopSub_CoC_VA-500-<year>_VA_<year>.pdf.
#         January 2026 and July 2024-2026: Homeward summary graphics
#         (homewardva.org/data-trends), read off the images and typed in.
#         Caveats:
#         - 2021's unsheltered count is HUD-flagged: COVID-era guidance let CoCs skip the
#           in-person unsheltered survey, so 2021's unsheltered figure may undercount.
#         - January 2026 has no official unsheltered count (weather); the 618 is 363
#           year-round + 255 seasonal/overflow shelter occupants, all counted as sheltered.
#           Not comparable with earlier Januaries.
#         - July counts are a supplemental regional count, not the HUD January count.
#         - July 2026: Homeward's summary tile shows 286 unsheltered but its bar chart shows
#           287. 287 is used because 613 total - 326 year-round shelter = 287.
#         - Homeward's January 2025 graphic (333 + 184 = 517 sheltered, 660 total) is one
#           person above the HUD PopSub figures kept here (516, 659).
#         - Exact count dates for January 2026, July 2025, and July 2026 are not published
#           in the source graphics, so pit_date is NA for those rows.
# Output: data/pit_homeless.rds  (+ data-out/pit_homeless.csv)

## 1. Setup ----
library(tidyverse)
source("_common.R") # export_csv()

## 2. Transcribed PIT counts ----
pit_homeless <- tribble(
  ~year, ~season,   ~pit_date,    ~sheltered, ~unsheltered, ~total_persons, ~note,
  2020,  "January", "2020-01-22", 416,        130,          546,            NA_character_,
  2021,  "January", "2021-01-27", 736,        98,           834,            "unsheltered count COVID-flagged by HUD; may undercount",
  2022,  "January", "2022-01-26", 612,        85,           697,            NA_character_,
  2023,  "January", "2023-01-25", 502,        188,          690,            NA_character_,
  2024,  "January", "2024-01-24", 475,        206,          681,            NA_character_,
  2025,  "January", "2025-01-22", 516,        143,          659,            NA_character_,
  2026,  "January", NA,           618,        NA,           618,            "no official unsheltered count (weather); sheltered = 363 year-round + 255 seasonal/overflow; Homeward source",
  2024,  "July",    "2024-07-24", 318,        267,          585,            "Homeward source",
  2025,  "July",    NA,           333,        347,          680,            "Homeward source",
  2026,  "July",    NA,           326,        287,          613,            "Homeward source; summary tile shows 286 unsheltered, chart shows 287; 287 reconciles to total"
) |>
  mutate(
    pit_date = as.Date(pit_date),
    unsheltered_counted = !is.na(unsheltered)
  )

## 3. Write output ----
write_rds(pit_homeless, "data/pit_homeless.rds")
export_csv(pit_homeless, "pit_homeless")
message("Wrote data/pit_homeless.rds + data-out/pit_homeless.csv (", nrow(pit_homeless), " rows)")

## 4. Validate ----
d <- read_rds("data/pit_homeless.rds")
stopifnot(
  nrow(d) == 10,
  setequal(d$season, c("January", "July")),
  sum(d$season == "January") == 7,
  sum(d$season == "July") == 3,
  setequal(d$year[d$season == "January"], 2020:2026),
  setequal(d$year[d$season == "July"], 2024:2026),
  !anyNA(d$total_persons),
  all(d$sheltered + coalesce(d$unsheltered, 0) == d$total_persons),
  sum(!d$unsheltered_counted) == 1,
  d$year[!d$unsheltered_counted] == 2026,
  d$season[!d$unsheltered_counted] == "January"
)

message("PIT total persons by season and year:")
print(d |> select(season, year, sheltered, unsheltered, total_persons) |> arrange(season, year))
message("pit_homeless.R validation passed.")
