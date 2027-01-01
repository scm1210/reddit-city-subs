# shared setup for the r analysis scripts
# every script starts with: source("R/setup.R")
# holds packages, paths, theme, display names, colors, captions, events, and the save helper
# so every figure looks the same and a change here updates all of them

if(!require("pacman")) install.packages("pacman")
library(pacman)
pacman::p_load(tidyverse,arrow,ggrepel,NatParksPalettes,tidylo,tidytext,maps,mapproj,ggwordcloud,SnowballC, install = TRUE)

# paths ----
# data lives outside the repo so nothing private ends up on github
tabs <- "~/liwc_reddit/r_tables"
figs <- "~/liwc_reddit/figures"
dir.create(figs, showWarnings = FALSE)

# theme ----
# futura everywhere, centered titles, no gridlines
font <- "Futura Medium"

plot_aes = theme_minimal(base_family = font, base_size = 12) +
  theme(
    plot.title = element_text(size = 16, hjust = 0.5, margin = margin(b = 4)),
    plot.subtitle = element_text(size = 11, hjust = 0.5, color = "grey35", margin = margin(b = 10)),
    plot.caption = element_text(size = 8.5, hjust = 0.5, color = "grey45", margin = margin(t = 10)),
    plot.title.position = "plot",   # center over the whole figure, not just the panel
    plot.caption.position = "plot",
    panel.grid = element_blank(),   # no gridlines
    axis.line = element_line(color = "grey70", linewidth = 0.3),
    axis.ticks = element_line(color = "grey70", linewidth = 0.3),
    axis.text = element_text(color = "black"),
    strip.text = element_text(size = 12, hjust = 0.5),
    legend.position = "bottom",
    plot.background = element_rect(fill = "white", color = NA)
  )

# plain text layers default to futura too (ggrepel layers still get family = font in each call)
update_geom_defaults("text", list(family = font))
update_geom_defaults("label", list(family = font))

# display names ----
# ids stay as they are in the data; these are only for what readers see

metro_names <- c(
  atlanta = "Atlanta", austin = "Austin", baltimore = "Baltimore", boston = "Boston",
  charlotte = "Charlotte", chicago = "Chicago", columbus = "Columbus", dallas = "Dallas",
  denver = "Denver", detroit = "Detroit", houston = "Houston", kansascity = "Kansas City",
  losangeles = "Los Angeles", minneapolis_stpaul = "Minneapolis–St. Paul", nashville = "Nashville",
  neworleans = "New Orleans", nyc = "New York", orlando = "Orlando", philadelphia = "Philadelphia",
  phoenix = "Phoenix", portland = "Portland", raleigh = "Raleigh", saltlakecity = "Salt Lake City",
  sandiego = "San Diego", sanfrancisco = "San Francisco", seattle = "Seattle", stlouis = "St. Louis",
  tampa = "Tampa", vegas = "Las Vegas", washingtondc = "Washington, DC"
)

liwc_names <- c(
  i = "“I” words", we = "“We” words", you = "“You” words", Social = "Social words",
  affiliation = "Affiliation", cogproc = "Cognitive processing", emotion = "Emotion words",
  emo_pos = "Positive emotion", emo_neg = "Negative emotion", emo_anx = "Anxiety",
  emo_anger = "Anger", emo_sad = "Sadness", mental = "Mental health words", health = "Health words",
  illness = "Illness words", death = "Death words", focuspast = "Past focus",
  focuspresent = "Present focus", focusfuture = "Future focus", Analytic = "Analytic thinking"
)

brfss_names <- c(
  depression = "Ever diagnosed with depression (%)", fair_poor_health = "Fair or poor health (%)",
  bmi = "Obesity (%)", any_drink = "Any drinking, past 30 days (%)", binge = "Binge drinking (%)",
  chd = "Coronary heart disease (%)", stroke = "Ever had a stroke (%)", heart_attack = "Ever had a heart attack (%)"
)

cats     <- names(liwc_names)  # liwc columns in the metro tables
outcomes <- names(brfss_names) # brfss columns in brfss_metro_avg

# colors ----

# one fixed color per metro, keyed by id, used in every plot
metros <- names(metro_names)
metro_cols <- setNames(natparks.pals("Arches", length(metros), type = "continuous"), metros)

# emotion categories: okabe-ito colors, readable with color blindness
cat_cols <- c(emo_anger = "#D55E00", emo_anx = "#E69F00", emo_sad = "#0072B2",
              emo_pos = "#009E73", we = "#CC79A7", i = "#56B4E9")

# city clusters (from distinctiveness.R), in cluster order 1-4; same colors as the pipeline page
cluster_cols <- c("#CC79A7", "#E69F00", "#009E73", "#0072B2")

# 1st / 2nd / 3rd most distinctive topic in the word clouds
rank_cols <- c("1" = "#0072B2", "2" = "#E69F00", "3" = "#009E73")

# captions ----
# source line under every figure
cap_data   <- "Data: 32 US city subreddits, 2013–2023"
cap_topics <- paste(cap_data, "· Topics: BERTopic (259 topics, place names masked)")
cap_sig    <- paste(cap_topics, "· Distinctiveness: weighted log-odds")
cap_liwc   <- paste(cap_data, "· Language: LIWC-22, each person weighted equally")
cap_brfss  <- paste(cap_liwc, "\nHealth: CDC BRFSS SMART metro estimates, 2013–2023 averages · Detroit, Las Vegas, San Diego not covered")

# major events for the time plots ----
# ranges (start != end) get a shaded band, single days get a dashed line
# lab_y = how high the label sits (0 = bottom of the data range, 1 = top), staggered so labels don't overlap
events <- tribble(
  ~label,                    ~start,       ~end,         ~lab_y,
  "2016 election",           "2016-11-08", "2016-11-08", 1.00,
  "COVID-19 lockdowns",      "2020-03-15", "2020-06-15", 1.00,
  "George Floyd protests",   "2020-05-25", "2020-07-31", 0.90,
  "2020 election",           "2020-11-03", "2020-11-03", 0.80,
  "Jan. 6",                  "2021-01-06", "2021-01-06", 0.70,
  "Dobbs decision",          "2022-06-24", "2022-06-24", 1.00
) |>
  mutate(across(c(start, end), as.Date))

# layers to add to any plot with a date x axis; lo and hi = the y range of the data
add_events <- function(lo, hi) {
  ev <- events |> mutate(y = lo + lab_y * (hi - lo))
  list(
    geom_rect(data = filter(ev, start != end),                 # shaded bands for ranges
              aes(xmin = start, xmax = end, ymin = -Inf, ymax = Inf),
              fill = "grey50", alpha = 0.12, inherit.aes = FALSE),
    geom_vline(data = filter(ev, start == end),                 # dashed lines for single days
               aes(xintercept = start), color = "grey50", linetype = "dashed", linewidth = 0.3),
    geom_text(data = ev, aes(x = start + 15, y = y, label = label), # label just right of the start
              hjust = 0, size = 3, color = "grey25", inherit.aes = FALSE)
  )
}

# map coordinates ----
coords <- tribble(
  ~metro, ~lat, ~lon,
  "atlanta", 33.75, -84.39,  "austin", 30.27, -97.74,  "baltimore", 39.29, -76.61,
  "boston", 42.36, -71.06,  "charlotte", 35.23, -80.84,  "chicago", 41.88, -87.63,
  "columbus", 39.96, -83.00,  "dallas", 32.78, -96.80,  "denver", 39.74, -104.99,
  "detroit", 42.33, -83.05,  "houston", 29.76, -95.37,  "kansascity", 39.10, -94.58,
  "losangeles", 34.05, -118.24,  "minneapolis_stpaul", 44.98, -93.27,  "nashville", 36.16, -86.78,
  "neworleans", 29.95, -90.07,  "nyc", 40.71, -74.01,  "orlando", 28.54, -81.38,
  "philadelphia", 39.95, -75.17,  "phoenix", 33.45, -112.07,  "portland", 45.52, -122.68,
  "raleigh", 35.78, -78.64,  "saltlakecity", 40.76, -111.89,  "sandiego", 32.72, -117.16,
  "sanfrancisco", 37.78, -122.42,  "seattle", 47.61, -122.33,  "stlouis", 38.63, -90.20,
  "tampa", 27.95, -82.46,  "vegas", 36.17, -115.14,  "washingtondc", 38.91, -77.04
)

# topic names ----
# gemma's names if they exist, keywords otherwise
topic_labels <- read_csv(file.path(tabs, "topic_labels.csv"), show_col_types = FALSE)
gem_path <- file.path(tabs, "topic_labels_gemma.csv")

topic_lab <- topic_labels |> select(topic, label_kw)
if (file.exists(gem_path)) {
  topic_lab <- topic_lab |>
    left_join(read_csv(gem_path, show_col_types = FALSE) |> select(topic, label_gemma), by = "topic") |>
    mutate(name = coalesce(label_gemma, label_kw))
} else {
  topic_lab <- topic_lab |> mutate(name = label_kw)
}

# check: different topics that got the same name
# topic_lab |> group_by(name) |> filter(n() > 1) |> arrange(name) |> print(n = 50)

# hand fixes for duplicate names: add a row per topic to rename, e.g.
# fixes <- add_row(fixes, topic = 108, label_fix = "Restaurant reviews (menus)")
fixes <- tibble(topic = numeric(), label_fix = character())

topic_lab <- topic_lab |>
  left_join(fixes, by = "topic") |>
  mutate(name = coalesce(label_fix, name)) |>
  select(-label_fix) |>
  group_by(name) |>
  mutate(name = if (n() > 1) paste0(name, " (", topic, ")") else name) |> # any duplicates left get their topic number
  ungroup()

# topics by metro-month ----
# used by the explore and distinctiveness scripts
load_metro_topics <- function() {
  read_parquet(file.path(tabs, "topic_city_month.parquet")) |>
    filter(topic != -1,                               # drop texts below the similarity cutoff
           month >= as.Date("2013-01-01")) |>         # every subreddit is busy by 2013
    group_by(metro, month, topic) |>
    summarise(n = sum(n), .groups = "drop") |>        # combine subreddits within a metro
    complete(nesting(metro, month), topic, fill = list(n = 0)) |> # missing = 0, only for metro-months that exist
    group_by(metro, month) |>
    mutate(share = n / sum(n) * 100) |>               # % of that metro-month's topic-assigned texts
    ungroup() |>
    left_join(topic_lab, by = "topic")
}

# saving ----
# one standard size per figure type; each figure saved twice:
# full resolution (300 dpi) and a lighter web copy (150 dpi, still sharp on retina screens)
fig_sizes <- list(
  wide   = c(11, 6.5),  # time series, line plots
  square = c(10, 10),   # scatterplots, heatmaps, bar panels
  tall   = c(16, 20),   # 30-panel facets
  map    = c(18, 11)    # maps
)

save_fig <- function(p, name, size = "wide") {
  s <- fig_sizes[[size]]
  ggsave(file.path(figs, paste0(name, ".png")), p, width = s[1], height = s[2], dpi = 300)
  ggsave(file.path(figs, paste0(name, "_web.png")), p, width = s[1], height = s[2], dpi = 150)
}