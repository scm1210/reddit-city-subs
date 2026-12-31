if(!require("pacman")) install.packages("pacman")
library(pacman)
pacman::p_load(tidyverse,arrow,ggrepel,NatParksPalettes,tidylo,tidytext,maps,ggwordcloud,SnowballC,mapproj, install = TRUE)

plot_aes = theme_minimal() +
  theme(
    legend.position = "bottom",
    legend.direction     = "horizontal",
    legend.justification = "center",
    legend.text          = element_text(size = 11, margin = margin(r = 14, l = 4)),   # space between items
    legend.key.width     = unit(1.8, "lines"),                                     # longer line samples
    legend.key.height    = unit(0.8, "lines"),
    legend.background    = element_rect(color = "black", fill = "white", linewidth = 0.4),
    legend.margin        = margin(t = 3, r = 6, b = 3, l = 6),   # padding inside the box (replaces the earlier legend.margin)
    legend.box.spacing   = unit(4, "pt"),
    text = element_text(size = 12, family = "Futura Medium"),
    axis.text = element_text(color = "black"),
    axis.ticks.y = element_blank(),
  )

tabs <- "~/liwc_reddit/r_tables"
figs <- "~/liwc_reddit/figures" # saved plots go here, outside the repo
dir.create(figs, showWarnings = FALSE)
list.files(tabs)

metro_w    <- read_parquet(file.path(tabs, "liwc_metro_week.parquet"))
metro_m    <- read_parquet(file.path(tabs, "liwc_metro_month.parquet"))
brfss <- read_parquet(file.path(tabs, "brfss_metro_avg.parquet"))

# one fixed color per metro, used in every plot
metros <- sort(unique(metro_m$metro))
metro_cols <- setNames(natparks.pals("Arches", length(metros), type = "continuous"), metros)

nrow(metro_w); range(metro_w$week); n_distinct(metro_w$metro)
nrow(metro_m); range(metro_m$month)
summary(metro_m$n_users)

# metro-level liwc x brfss ----

cats <- c("i", "we", "you", "Social", "affiliation", "cogproc", "emotion", "emo_pos", "emo_neg",
          "emo_anx", "emo_anger", "emo_sad", "mental", "health", "illness", "death",
          "focuspast", "focuspresent", "focusfuture", "Analytic")
outcomes <- c("depression", "fair_poor_health", "bmi", "any_drink", "binge", "chd", "stroke", "heart_attack")

# one number per metro: average of its monthly scores, 2013-2023
metro_liwc <- metro_m |>
  group_by(metro) |>
  summarise(across(all_of(cats), mean))

# join to brfss (27 metros; detroit, sandiego, vegas have no brfss after 2012)
mb <- metro_liwc |> inner_join(brfss, by = "metro")
nrow(mb) # should be 27

# correlations: liwc categories (rows) x health outcomes (columns)
# pairwise since one metro is missing stroke
mb |> filter(is.na(stroke)) |> select(metro, years)
r <- cor(mb[cats], mb[outcomes], use = "pairwise.complete.obs")
round(r, 2)

# scatter function: one point per metro
metro_scatter <- function(x, y) {
  r_xy <- cor(mb[[x]], mb[[y]], use = "complete.obs")
  mb |>
    ggplot(aes(.data[[x]], .data[[y]], label = metro, color = metro)) +
    geom_smooth(aes(group = 1), method = "lm", se = TRUE, color = "grey60", fill = "grey85") + # one line for all metros
    geom_point(aes(shape = thin), size = 2.5) +
    geom_text_repel(size = 3, family = "Futura Medium", max.overlaps = 30, show.legend = FALSE) +
    scale_color_manual(values = metro_cols, guide = "none") + # names already label the points
    scale_shape_manual(values = c(`FALSE` = 16, `TRUE` = 1), guide = "none") + # hollow = sanfrancisco (3 yrs brfss)
    labs(x = x, y = y, title = paste0(x, " vs ", y, "  (r = ", round(r_xy, 2), ")")) +
    plot_aes
}

metro_scatter("focuspast", "bmi")
metro_scatter("we", "depression")
metro_scatter("emo_sad", "depression")
metro_scatter("i","depression")

# liwc over time ----

# all-metro average, each metro counts equally
overall_m <- metro_m |>
  group_by(month) |>
  summarise(across(all_of(cats), mean), .groups = "drop")

liwc_time = function(y){
  y_lab <- if (y %in% c("Analytic", "WC", "n_users")) y else paste0(y, " (% of words)") # Analytic etc. aren't percentages
  ggplot() + # empty: each layer brings its own data
    geom_line(data = metro_m, aes(month, .data[[y]], group = metro, color = metro),
              alpha = 0.35, linewidth = 0.4) +
    geom_line(data = overall_m, aes(month, .data[[y]]),
              color = "black", linewidth = 1.2) +
    geom_vline(xintercept = as.Date("2020-03-01"), linetype = "dashed", color = "red") +
    scale_color_manual(values = metro_cols) +
    labs(x = NULL, y = y_lab, color = NULL, title = paste0(y, " by metro, monthly (black = all-metro average)")) +
    plot_aes +
    theme(legend.position = "none")
}

liwc_time("emo_anx")
liwc_time("we")
liwc_time("Analytic")
liwc_time("i")
for (v in cats) print(liwc_time(v))

# topics ----

topic_m <- read_parquet(file.path(tabs, "topic_city_month.parquet"))
labels  <- read_csv(file.path(tabs, "topic_labels.csv"))

names(topic_m)
names(labels)
head(labels)

metro_topic_m <- topic_m |>
  filter(topic != -1,
         month >= as.Date("2013-01-01")) |>
  group_by(metro, month, topic) |>
  summarise(n = sum(n), .groups = "drop") |>      # combine subreddits within a metro
  complete(nesting(metro, month), topic, fill = list(n = 0)) |> # missing = 0, only for metro-months that exist
  group_by(metro, month) |>
  mutate(share = n / sum(n) * 100) |>             # % of that metro-month's topic-assigned texts
  ungroup() |>
  left_join(labels, by = "topic")

# should add to 100
metro_topic_m |> group_by(metro, month) |> summarise(tot = sum(share)) |> summary()

# biggest topics overall
top_topics <- metro_topic_m |>
  group_by(topic, label_kw) |>
  summarise(share = mean(share), .groups = "drop") |>
  arrange(desc(share))
print(top_topics, n = 20)

# biggest jump: 2020 average vs 2019 average
metro_topic_m |>
  mutate(yr = year(month)) |>
  filter(yr %in% c(2019, 2020)) |>
  group_by(topic, label_kw, yr) |>
  summarise(share = mean(share), .groups = "drop") |>
  pivot_wider(names_from = yr, values_from = share, names_prefix = "y") |>
  mutate(change = y2020 - y2019) |>
  arrange(desc(change)) |>
  print(n = 15)

# all-metro average per topic, each metro counts equally
overall_topic_m <- metro_topic_m |>
  group_by(month, topic, label_kw) |>
  summarise(share = mean(share), .groups = "drop")

topic_time <- function(t) {
  lab <- labels$label_kw[labels$topic == t]

  ggplot() +
    geom_line(data = filter(metro_topic_m, topic == t),
              aes(month, share, group = metro, color = metro),
              alpha = 0.35, linewidth = 0.4) +
    geom_line(data = filter(overall_topic_m, topic == t),
              aes(month, share), color = "black", linewidth = 1.2) +
    geom_vline(xintercept = as.Date("2020-03-01"), linetype = "dashed", color = "red") +
    scale_color_manual(values = metro_cols) +
    labs(x = NULL, y = "% of topic-assigned texts", color = NULL,
         title = paste0("Topic ", t, ": ", lab)) +
    plot_aes +
    theme(legend.position = "none")
}

topic_time(52)   # covid
topic_time(26)   # protests
topic_time(174)  # unemployment
topic_time(116)  # cost of living / moving

# plot the 25 biggest topics
for (t in head(top_topics$topic, 25)) print(topic_time(t))

# city signatures: weighted log-odds ----
# (city similarity and distinctiveness by year are in the distinctiveness script)

sig <- metro_topic_m |>
  group_by(metro, topic, label_kw) |>
  summarise(n = sum(n), .groups = "drop") |>
  bind_log_odds(set = metro, feature = topic, n = n) # adds log_odds_weighted (a z-score)

# top 5 per metro
top_sig <- sig |>
  group_by(metro) |>
  slice_max(log_odds_weighted, n = 5) |>
  ungroup()

top_sig |> filter(metro %in% c("saltlakecity", "vegas", "neworleans", "boston"))

p_sig <- top_sig |>
  mutate(label_kw = reorder_within(label_kw, log_odds_weighted, metro)) |>
  ggplot(aes(log_odds_weighted, label_kw, fill = metro)) +
  geom_col(show.legend = FALSE) +
  scale_y_reordered() +
  scale_fill_manual(values = metro_cols) +
  facet_wrap(~ metro, scales = "free_y", ncol = 5) +
  labs(x = "Weighted log-odds (z)", y = NULL, title = "Most distinctive topics by metro") +
  plot_aes +
  theme(axis.text.y = element_text(size = 7))

ggsave(file.path(figs, "signatures.png"), p_sig, width = 16, height = 20, dpi = 300) # too big for the plot pane

# map of signature topics ----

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

states <- map_data("state")

# top 3 distinctive topics per metro, leaving out place talk (148) and trolling (9)
top3 <- sig |>
  filter(!topic %in% c(148, 9)) |>
  group_by(metro) |>
  slice_max(log_odds_weighted, n = 3) |>
  ungroup()

# one short label per metro: first keyword of each topic
map_lab <- top3 |>
  mutate(kw = str_extract(label_kw, "^[^,]+")) |> # text before the first comma
  group_by(metro) |>
  summarise(lab = paste(kw, collapse = " · "), .groups = "drop") |>
  mutate(lab = paste0(metro, "\n", lab)) |>
  left_join(coords, by = "metro")

p_map <- ggplot() +
  geom_polygon(data = states, aes(long, lat, group = group),
               fill = "#F3EFE6", color = "white", linewidth = 0.4) +
  geom_point(data = map_lab, aes(lon, lat, color = metro), size = 3.5) +
  geom_label_repel(data = map_lab, aes(lon, lat, label = lab, color = metro),
                   size = 2.6, family = "Futura Medium", lineheight = 0.9,
                   fill = alpha("white", 0.9), label.size = 0, label.padding = unit(0.2, "lines"),
                   box.padding = 0.5, min.segment.length = 0, segment.size = 0.3,
                   max.overlaps = 50, seed = 42, show.legend = FALSE) +
  scale_color_manual(values = metro_cols, guide = "none") +
  coord_map("albers", lat0 = 29.5, lat1 = 45.5) +
  labs(title = "What makes each city's subreddit distinctive",
       subtitle = "Top 3 topics by weighted log-odds vs all other metros, 2013–2023") +
  theme_void() +
  theme(text = element_text(family = "Futura Medium"),
        plot.title = element_text(size = 18, hjust = 0.5),
        plot.subtitle = element_text(size = 11, hjust = 0.5, color = "grey40"),
        plot.background = element_rect(fill = "white", color = NA))

ggsave(file.path(figs, "signature_map.png"), p_map, width = 14, height = 9, dpi = 300)

# word clouds of signature topics ----

tw <- read_parquet(file.path(tabs, "topic_words.parquet")) # topic, rank, word, weight

# words from each metro's top 3 topics, sized by topic-word weight x how distinctive the topic is
cloud <- top3 |>
  group_by(metro) |>
  mutate(t_rank = rank(-log_odds_weighted)) |>          # 1 = metro's most distinctive topic
  ungroup() |>
  inner_join(tw, by = "topic", relationship = "many-to-many") |>
  mutate(size = weight * log_odds_weighted,
         stem = wordStem(word)) |>                      # casino/casinos -> one word
  group_by(metro, stem) |>
  summarise(word = word[which.max(size)],              # keep the version with the biggest weight
            t_rank = t_rank[which.max(size)],          # and the topic it mostly comes from
            size = sum(size), .groups = "drop") |>
  group_by(metro) |>
  slice_max(size, n = 25, with_ties = FALSE) |>
  filter(!map_lgl(word, \(w) !str_detect(w, " ") &&
                    any(str_detect(word[str_detect(word, " ")], paste0("\\b", w, "\\b"))))) |> # drop "gras" if "mardi gras" is there
  mutate(size = sqrt(size / max(size))) |>  # scale within metro; sqrt compresses big outliers like "mormon"
  ungroup()

cloud_plot <- function(dat) {
  ggplot(dat, aes(label = word, size = size, color = factor(t_rank))) +
    geom_text_wordcloud(family = "Futura Medium", seed = 42, eccentricity = 1, rm_outside = TRUE) +
    scale_size_area(max_size = 6, guide = "none") +
    scale_color_manual(values = c("1" = "#1B3A5C", "2" = "#C0562F", "3" = "#5E8C61"),
                       labels = c("1st most distinctive topic", "2nd", "3rd"), name = NULL) +
    facet_wrap(~ metro, ncol = 5) +
    labs(title = "City signatures: words from each metro's 3 most distinctive topics") +
    theme_void() +
    theme(text = element_text(family = "Futura Medium"),
          strip.text = element_text(size = 11, margin = margin(b = 4)),
          plot.title = element_text(size = 16, hjust = 0.5, margin = margin(b = 10)),
          plot.background = element_rect(fill = "white", color = NA),
          legend.position = "bottom",
          legend.text = element_text(size = 11),
          panel.spacing = unit(1, "lines"))
}

# preview a few metros in the pane
cloud_plot(filter(cloud, metro %in% c("saltlakecity", "vegas", "neworleans", "boston")))

# save all 30 (too big for the plot pane)
ggsave(file.path(figs, "signature_clouds.png"), cloud_plot(cloud), width = 16, height = 20, dpi = 300)

# word clouds on the map ----

# project lon/lat to albers x/y (same projection as before) so annotation_custom works
proj <- function(lon, lat) {
  p <- mapproject(lon, lat, projection = "albers", parameters = c(29.5, 45.5))
  tibble(x = p$x, y = p$y)
}

states_p <- states |> mutate(proj(long, lat))

# cloud box size as a share of the map width
w <- diff(range(states_p$x, na.rm = TRUE)) * 0.12
h <- w * 0.75

# nudges in cloud-widths (dx right, dy up); 0 = cloud sits on its city
nudges <- tribble(
  ~metro,               ~dx,  ~dy,
  "seattle",           -0.5,  0.6,
  "portland",          -1.2, -0.5,
  "sanfrancisco",      -1.2,  0.1,
  "losangeles",        -1.1, -0.5,
  "sandiego",          -0.2, -1.2,
  "vegas",             -0.2,  0.3,
  "phoenix",            0.2, -0.4,
  "minneapolis_stpaul",-0.4,  0.5,
  "chicago",            0.1,  1.3,
  "detroit",            0.9,  1.1,
  "kansascity",        -0.6,  0.1,
  "stlouis",           -0.3,  0.9,  # * up into the empty space below Minneapolis/Chicago
  "atlanta",            0.2, -1.3,  # * down into south Georgia, away from New Orleans
  "charlotte",          0.5, -1.0,
  "raleigh",            1.2, -1.0,  # * below Baltimore, left of DC
  "washingtondc",       2.0, -1.5,  # * further right, off the coast
  "baltimore",          1.8, -0.6,  # * spread the Northeast stack
  "philadelphia",       1.8,  0.2,  # *
  "nyc",                1.5,  1.0,
  "boston",             1.2,  1.6,  # *
  "dallas",             0.0,  0.9,
  "austin",            -0.8, -0.8,
  "houston",            0.6, -1.0,
  "orlando",            1.2,  0.0,  # * down a little, clear of Raleigh
  "tampa",             -0.4, -1.0
)

coords_p <- coords |>
  mutate(proj(lon, lat)) |>
  left_join(nudges, by = "metro") |>
  mutate(across(c(dx, dy), \(v) replace_na(v, 0)),
         cx = x + dx * w,  # where the cloud sits
         cy = y + dy * h)

# top 12 words per metro for the small clouds
cloud_small <- cloud |>
  group_by(metro) |>
  slice_max(size, n = 12, with_ties = FALSE) |>
  ungroup()

# fewer, bigger words for the instagram version (readable at phone size)
cloud_ig <- cloud |>
  group_by(metro) |>
  slice_max(size, n = 8, with_ties = FALSE) |>
  ungroup()

# one small cloud per metro, as a grob (no box, no padding)
make_cloud <- function(mt, dat, max_size) {
  p <- ggplot(filter(dat, metro == mt), aes(label = word, size = size, color = factor(t_rank))) +
    geom_text_wordcloud(family = "Futura Medium", seed = 42, eccentricity = 1, rm_outside = TRUE) +
    scale_size_area(max_size = max_size) +
    scale_color_manual(values = c("1" = "#1B3A5C", "2" = "#C0562F", "3" = "#5E8C61"), guide = "none") +
    labs(title = mt) +
    theme_void() +
    theme(plot.title = element_text(size = 9, hjust = 0.5, family = "Futura Medium", face = "bold"),
          plot.margin = margin(0, 0, 0, 0))
  ggplotGrob(p)
}

# base map: states, leader lines, city points
base_map <- ggplot() +
  geom_polygon(data = states_p, aes(x, y, group = group), fill = "#F3EFE6", color = "white", linewidth = 0.4) +
  geom_segment(data = filter(coords_p, dx != 0 | dy != 0), aes(x, y, xend = cx, yend = cy),
               color = "grey50", linewidth = 0.25) +
  geom_point(data = coords_p, aes(x, y), size = 1.2, color = "grey20") +
  coord_fixed(clip = "off") +
  labs(title = "What makes each city's subreddit distinctive",
       subtitle = "Words from each metro's 3 most distinctive topics (navy = 1st, orange = 2nd, green = 3rd), 2013–2023") +
  theme_void() +
  theme(text = element_text(family = "Futura Medium"),
        plot.title = element_text(size = 18, hjust = 0.5),
        plot.subtitle = element_text(size = 11, hjust = 0.5, color = "grey40"),
        plot.background = element_rect(fill = "white", color = NA),
        plot.margin = margin(5, 40, 5, 40))

# pin each cloud at its (nudged) spot
add_clouds <- function(p, dat, max_size) {
  for (i in seq_len(nrow(coords_p))) {
    p <- p +
      annotation_custom(make_cloud(coords_p$metro[i], dat, max_size),
                        xmin = coords_p$cx[i] - w / 2, xmax = coords_p$cx[i] + w / 2,
                        ymin = coords_p$cy[i] - h / 2, ymax = coords_p$cy[i] + h / 2)
  }
  p
}

pdf(NULL, width = 18, height = 11)  # invisible device so grob building doesn't use the plot pane
p_cloud_map <- add_clouds(base_map, cloud_small, max_size = 4.5) # desktop: 12 words
p_cloud_ig  <- add_clouds(base_map, cloud_ig, max_size = 5.5)    # instagram: 8 bigger words
dev.off()  # close the invisible device

# don't print these in the pane; open the pngs instead
ggsave(file.path(figs, "signature_cloud_map.png"), p_cloud_map, width = 18, height = 11, dpi = 500)

# instagram landscape: 18 x 11 is ~1.64:1, within instagram's 1.91:1 limit, so no cropping
# 2160 x 1320 px; instagram scales it to 1080 wide
ggsave(file.path(figs, "signature_cloud_map_instagram.png"), p_cloud_ig, width = 18, height = 11, dpi = 120)