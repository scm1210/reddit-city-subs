if(!require("pacman")) install.packages("pacman")
library(pacman)
pacman::p_load(tidyverse,arrow,install = TRUE)

# paths work on both the mac and della
on_della <- dir.exists("/scratch/gpfs/ENOOK/sm9518/reddit")
base     <- if (on_della) "/scratch/gpfs/ENOOK/sm9518/reddit/outputs" else "~/liwc_reddit"
liwc_dir <- if (on_della) file.path(base, "liwc_output_week") else file.path(base, "output")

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
  select(metro, author_id, week, month, WC, all_of(cats), Analytic_w) # keep only what we need
gc()

cats
summary(d$WC)

uw <- d |>
  group_by(metro, author_id, week) |>  # one row per person per week per metro; merges month-split pieces and the nyc/newyorkcity, twincities/minneapolis subs
  summarise(across(c(WC, all_of(cats), Analytic_w), sum), .groups = "drop") |>  # add up word counts, category counts, and Analytic*WC across those pieces
  filter(WC >= 25) |>  # drop user-weeks with fewer than 25 words in total, too little text for stable scores
  mutate(across(all_of(cats), ~ .x / WC * 100),  # category counts back to percentages of the combined user-week's words
         Analytic = Analytic_w / WC) |>  # word-weighted average of the per-piece Analytic scores (an approximation, not a rescore)
  select(-Analytic_w)  # drop the helper column

# get stuff by metro
metro_week <- uw |>
  group_by(metro, week) |>
  summarise(n_users = n(),
            WC = sum(WC),
            across(c(all_of(cats), Analytic), mean),
            .groups = "drop")

nrow(uw)
nrow(metro_week)
n_distinct(metro_week$metro)

# save the metro-week table (aggregate only; uw stays on della)
dir.create(file.path(base, "r_tables"), showWarnings = FALSE)
write_parquet(metro_week, file.path(base, "r_tables", "liwc_metro_week.parquet"))