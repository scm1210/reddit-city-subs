if(!require("pacman")) install.packages("pacman")
library(pacman)
pacman::p_load(tidyverse,arrow,install = TRUE)

# paths work on both the mac and della
on_della <- dir.exists("/scratch/gpfs/ENOOK/sm9518/reddit")
base     <- if (on_della) "/scratch/gpfs/ENOOK/sm9518/reddit/outputs" else "~/liwc_reddit"
liwc_dir <- if (on_della) file.path(base, "liwc_output_week") else file.path(base, "output")

dir.create(file.path(base, "r_tables"), showWarnings = FALSE)   # aggregates, ok to pull down
dir.create(file.path(base, "user_level"), showWarnings = FALSE) # user-level, stays on della

files <- list.files(liwc_dir, full.names = TRUE)
print(files,max=8)

liwc <- lapply(files, function(f) {
  # write a function to read in all the csvs
  x <- read_csv_arrow(f)
  x$city <- sub("liwc_(.*)\\.csv", "\\1", basename(f))
  x
}) %>% bind_rows() # bind them togetehr

# get the user ids
key <- open_dataset(file.path(base, "userweek_key_anon")) %>% collect()

names(liwc)
stopifnot(nrow(liwc)==nrow(key))

# rename the liwc columns

liwc = liwc |>
  rename(
    uw_id = `Row ID`
  ) |>
  select(-Segment)

d = key |>
  inner_join(liwc, by = c("city", "uw_id")) # join by city and uw_id since uw_id is numbered within each city
stopifnot(nrow(d) == nrow(key)) # make sure rows match

cats = setdiff(names(liwc), c("uw_id", "WC", "Analytic", "city")) # category names, grab before dropping liwc

# free up memory: liwc and key are already in d
rm(liwc, key)
gc()

# recompute
d <- d |>
  mutate(across(all_of(cats), ~ .x * WC / 100),
         Analytic_w = Analytic * WC) |> # multiple to be able to back transform later
  filter(!is.na(week), year(month) >= 2013) |> # 2013 on, same window as the topic model
  select(city, uw_id, metro, author_id, week, month, WC, all_of(cats), Analytic_w) # keep only what we need
gc()

# save the user-level counts so we never redo the join (stays on della)
write_parquet(d, file.path(base, "user_level", "liwc_counts.parquet"))

cats
summary(d$WC)

# person-period scores, then average across people within metro-period
# period is "week" or "month"
agg_period <- function(d, period) {
  up <- d |>
    group_by(metro, author_id, .data[[period]]) |>  # one row per person per period per metro; merges split pieces and the nyc/newyorkcity, twincities/minneapolis subs
    summarise(across(c(WC, all_of(cats), Analytic_w), sum), .groups = "drop") |>  # add up word counts, category counts, and Analytic*WC
    filter(WC >= 25) |>  # drop person-periods with fewer than 25 words
    mutate(across(all_of(cats), ~ .x / WC * 100),  # counts back to percentages
           Analytic = Analytic_w / WC) |>  # word-weighted average of Analytic (approximation, not a rescore)
    select(-Analytic_w)

  up |>
    group_by(metro, .data[[period]]) |>
    summarise(n_users = n(),
              WC = sum(WC),
              across(c(all_of(cats), Analytic), mean), # each person counts once
              .groups = "drop")
}

# weekly: drop the last week since the data ends friday 2023-03-31
metro_week <- agg_period(d, "week") |>
  filter(year(week) >= 2013, week < as.Date("2023-03-27"))

# monthly: march 2023 is complete so keep it
metro_month <- agg_period(d, "month")

nrow(metro_week)
nrow(metro_month)
n_distinct(metro_week$metro)
summary(metro_week$n_users)
summary(metro_month$n_users)

# save the aggregates (no users in these)
write_parquet(metro_week, file.path(base, "r_tables", "liwc_metro_week.parquet"))
write_parquet(metro_month, file.path(base, "r_tables", "liwc_metro_month.parquet"))