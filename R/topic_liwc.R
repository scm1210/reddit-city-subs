if(!require("pacman")) install.packages("pacman")
library(pacman)
pacman::p_load(tidyverse,arrow,install = TRUE)

# topic x liwc correlations at the person-month level (DLATK-style)
# runs on della: uses user-level data, only the correlation table is saved to r_tables

base <- "/scratch/gpfs/ENOOK/sm9518/reddit/outputs"
min_words <- 100 # person-months need enough words for stable liwc scores
min_texts <- 3   # and enough topic-assigned texts for a meaningful topic mix

# liwc counts per piece (2013 on), saved by load_liwc.R
d <- read_parquet(file.path(base, "user_level", "liwc_counts.parquet"))
cats <- setdiff(names(d), c("city", "uw_id", "metro", "author_id", "week", "month", "WC", "Analytic_w"))
cats

# one id per person-month-metro (the unit of analysis)
d <- d |>
  group_by(metro, author_id, month) |>
  mutate(unit = cur_group_id()) |>
  ungroup()

key <- d |> select(city, uw_id, unit) # links each piece to its unit

# liwc per unit: add up counts, then back to percentages
liwc_u <- d |>
  group_by(unit) |>
  summarise(across(c(WC, all_of(cats), Analytic_w), sum), .groups = "drop") |>
  filter(WC >= min_words) |>
  mutate(across(all_of(cats), ~ .x / WC * 100),
         Analytic = Analytic_w / WC) |>
  select(-Analytic_w)

cats_all <- c(cats, "Analytic")
rm(d); gc()

# topic mix per unit
files <- list.files(file.path(base, "uw_topics"), full.names = TRUE)

tp <- lapply(files, function(f) {
  x <- read_parquet(f)
  x$city <- sub("\\.parquet$", "", basename(f)) # uw_id is numbered within city
  x
}) |>
  bind_rows() |>
  filter(topic != -1) |>                               # drop texts below the similarity cutoff
  inner_join(key, by = c("city", "uw_id")) |>         # keeps 2013-on pieces only
  group_by(unit, topic) |>
  summarise(n = sum(n), .groups = "drop") |>
  group_by(unit) |>
  mutate(n_assigned = sum(n)) |>
  ungroup() |>
  filter(n_assigned >= min_texts) |>
  mutate(share = n / n_assigned) |>                    # topic share within the person-month
  select(unit, topic, share)

rm(key); gc()

# keep units that pass both filters
units <- intersect(liwc_u$unit, unique(tp$unit))
liwc_u <- liwc_u |> filter(unit %in% units)
tp <- tp |> filter(unit %in% units)
N <- length(units)
N

# correlations from sums, so we never build a units x 259 topics matrix
# r = (N*sum(xy) - sum(x)*sum(y)) / sqrt((N*sum(x^2) - sum(x)^2) * (N*sum(y^2) - sum(y)^2))
# x (topic share) is 0 for most topics in most units, so its sums only need the nonzero rows

# liwc sums over all units
y_sums <- liwc_u |>
  summarise(across(all_of(cats_all), list(s = sum, ss = ~ sum(.x^2)))) |>
  pivot_longer(everything(), names_to = c("cat", ".value"), names_pattern = "(.*)_(s|ss)$")

# topic sums (nonzero rows only)
x_sums <- tp |>
  group_by(topic) |>
  summarise(n_units = n(), sx = sum(share), sxx = sum(share^2), .groups = "drop")

# cross-products
xy <- tp |>
  inner_join(liwc_u |> select(unit, all_of(cats_all)), by = "unit") |>
  group_by(topic) |>
  summarise(across(all_of(cats_all), ~ sum(share * .x)), .groups = "drop") |>
  pivot_longer(-topic, names_to = "cat", values_to = "sxy")

res <- xy |>
  left_join(x_sums, by = "topic") |>
  left_join(y_sums, by = "cat") |>
  mutate(r = (N * sxy - sx * s) / sqrt((N * sxx - sx^2) * (N * ss - s^2)),
         t = r * sqrt((N - 2) / (1 - r^2)),
         p = 2 * pt(-abs(t), df = N - 2),
         N = N) |>
  mutate(p_bh = p.adjust(p, method = "BH")) |> # benjamini-hochberg across all topic x category tests
  select(topic, cat, r, p, p_bh, n_units, N)

summary(res$r)
res |> arrange(desc(abs(r))) |> print(n = 20)

# save (aggregate: one row per topic x category, no users)
write_parquet(res, file.path(base, "r_tables", "topic_liwc_cor.parquet"))
