source("R/setup.R") # packages, theme, names, colors, captions, events, save_fig

# liwc trends, liwc x brfss, topic trends, city signatures, signature maps
# titles marked "draft title" are placeholders: rewrite them in your own words

metro_w <- read_parquet(file.path(tabs, "liwc_metro_week.parquet"))
metro_m <- read_parquet(file.path(tabs, "liwc_metro_month.parquet"))
brfss   <- read_parquet(file.path(tabs, "brfss_metro_avg.parquet"))

# checks
# nrow(metro_w); range(metro_w$week); n_distinct(metro_w$metro)
# nrow(metro_m); range(metro_m$month)
# summary(metro_m$n_users)

# metro-level liwc x brfss ----

# one number per metro: average of its monthly scores, 2013-2023
metro_liwc <- metro_m |>
  group_by(metro) |>
  summarise(across(all_of(cats), mean))

# join to brfss (27 metros; detroit, sandiego, vegas have no brfss after 2012)
mb <- metro_liwc |> inner_join(brfss, by = "metro")
nrow(mb) # should be 27

# correlations: liwc categories (rows) x health outcomes (columns)
# pairwise since one metro is missing stroke
r <- cor(mb[cats], mb[outcomes], use = "pairwise.complete.obs")
round(r, 2)

# scatter function: one point per metro
metro_scatter <- function(x, y, title = NULL) {
  ok <- complete.cases(mb[c(x, y)])
  r_xy <- cor(mb[[x]][ok], mb[[y]][ok])
  ci <- tanh(atanh(r_xy) + c(-1.96, 1.96) / sqrt(sum(ok) - 3)) # 95% ci for r (fisher z)
  mb |>
    ggplot(aes(.data[[x]], .data[[y]], label = metro_names[metro], color = metro)) +
    geom_smooth(aes(group = 1), method = "lm", se = TRUE, color = "grey60", fill = "grey85") + # one line for all metros, with 95% band
    geom_point(aes(shape = thin), size = 2.5) +
    geom_text_repel(size = 3, family = font, max.overlaps = 30, show.legend = FALSE) +
    scale_color_manual(values = metro_cols, guide = "none") + # names already label the points
    scale_shape_manual(values = c(`FALSE` = 16, `TRUE` = 1), guide = "none") + # hollow = san francisco (3 yrs brfss)
    labs(x = unname(liwc_names[x]), y = unname(brfss_names[y]),
         title = title %||% paste0(liwc_names[x], " and ", sub(" \\(%\\)", "", brfss_names[y])),
         subtitle = paste0("r = ", sprintf("%.2f", r_xy), " [95% CI ", sprintf("%.2f", ci[1]), ", ", sprintf("%.2f", ci[2]), "] across ",
                           sum(ok), " metros · band = 95% CI of the fit · hollow point = only 3 years of CDC data"),
         caption = cap_brfss) +
    plot_aes
}

p_bmi <- metro_scatter("focuspast", "bmi") # draft title goes in title = "..."
p_dep <- metro_scatter("we", "depression")
metro_scatter("emo_sad", "depression")
metro_scatter("i", "depression")

save_fig(p_bmi, "scatter_pastfocus_obesity", "square")
save_fig(p_dep, "scatter_we_depression", "square")

# liwc over time ----

# all-metro average, each metro counts equally, with a 95% ci across metros
overall_m <- metro_m |>
  group_by(month) |>
  summarise(across(all_of(cats), list(avg = mean, se = ~ sd(.x) / sqrt(n()))), .groups = "drop")

liwc_time = function(y, title = NULL){
  y_lab <- if (y == "Analytic") unname(liwc_names[y]) else paste0(liwc_names[y], " (% of words)") # analytic isn't a percentage
  rng <- range(metro_m[[y]], na.rm = TRUE) # for placing the event labels
  ggplot() + # empty: each layer brings its own data
    add_events(rng[1], rng[2]) +           # shaded ranges, dashed lines, labels
    geom_line(data = metro_m, aes(month, .data[[y]], group = metro, color = metro),
              alpha = 0.35, linewidth = 0.4) +
    geom_ribbon(data = overall_m, aes(month, ymin = .data[[paste0(y, "_avg")]] - 1.96 * .data[[paste0(y, "_se")]],
                                      ymax = .data[[paste0(y, "_avg")]] + 1.96 * .data[[paste0(y, "_se")]]),
                fill = "black", alpha = 0.2) +                             # 95% ci of the average
    geom_line(data = overall_m, aes(month, .data[[paste0(y, "_avg")]]),
              color = "black", linewidth = 1.2) +
    scale_color_manual(values = metro_cols) +
    coord_cartesian(clip = "off") +
    labs(x = NULL, y = y_lab, color = NULL,
         title = title %||% paste0(liwc_names[y], " in city subreddits, monthly"),
         subtitle = "Thin lines = metros · black = average of all 30 metros, with 95% CI",
         caption = cap_liwc) +
    plot_aes +
    theme(legend.position = "none")
}

p_anx <- liwc_time("emo_anx") # draft title goes in title = "..."
p_we  <- liwc_time("we")
liwc_time("Analytic")
liwc_time("i")
# for (v in cats) print(liwc_time(v)) # flip through all of them

save_fig(p_anx, "liwc_anxiety_monthly", "wide")
save_fig(p_we, "liwc_we_monthly", "wide")

# seasonality (for the caveat) ----
# compare each month with its own metro and year, so trends and covid don't swamp the seasonal pattern

seas_cats <- c("emo_sad", "emo_pos")

seas_prof <- metro_m |>
  mutate(yr = year(month), mo = month(month)) |>
  filter(yr <= 2022) |>                                    # full years only
  group_by(metro, yr) |>
  mutate(across(all_of(seas_cats), \(v) v - mean(v))) |>   # deviation from that metro-year's average
  group_by(metro, mo) |>
  summarise(across(all_of(seas_cats), mean), .groups = "drop") |> # average seasonal profile per metro
  left_join(select(coords, metro, lat), by = "metro") |>
  pivot_longer(all_of(seas_cats), names_to = "cat", values_to = "dev") |>
  mutate(cat = factor(liwc_names[cat], levels = liwc_names[seas_cats]))

# all-metro average by month, with 95% ci across metros
seas_avg <- seas_prof |>
  group_by(cat, mo) |>
  summarise(avg = mean(dev), se = sd(dev) / sqrt(n()), .groups = "drop")

p_seas <- ggplot() +
  geom_hline(yintercept = 0, color = "grey70", linewidth = 0.3) +
  geom_line(data = seas_prof, aes(mo, dev, group = metro, color = lat), linewidth = 0.5, alpha = 0.7) +
  geom_ribbon(data = seas_avg, aes(x = mo, ymin = avg - 1.96 * se, ymax = avg + 1.96 * se),
              fill = "grey20", alpha = 0.3) +                       # 95% ci of the average
  geom_line(data = seas_avg, aes(mo, avg), color = "black", linewidth = 0.9) +
  scale_x_continuous(breaks = 1:12, labels = month.abb) +
  scale_color_gradient(low = "#E69F00", high = "#0072B2", name = "Latitude (°N)") + # south = orange, north = blue
  facet_wrap(~ cat, ncol = 2, scales = "free_y") +
  labs(x = NULL, y = "Difference from the metro's yearly average (% of words)",
       title = "Emotion language has a mild seasonal rhythm", # draft title
       subtitle = "Each line = one metro's average month, 2013–2022 · black = all metros, with 95% CI",
       caption = cap_liwc) +
  plot_aes +
  theme(legend.key.width = unit(2.5, "lines"))
p_seas

save_fig(p_seas, "seasonality_sad_pos", "wide")

# does the winter-summer gap grow with latitude?
seas_prof |>
  mutate(season = case_when(mo %in% c(12, 1, 2) ~ "winter", mo %in% c(6, 7, 8) ~ "summer")) |>
  filter(!is.na(season)) |>
  group_by(cat, metro, lat, season) |>
  summarise(dev = mean(dev), .groups = "drop") |>
  pivot_wider(names_from = season, values_from = dev) |>
  group_by(cat) |>
  summarise(r_gap_lat = cor(winter - summer, lat)) # positive = northern metros shift more in winter

# seasonality by city cluster ----
# same seasonal profiles, but one line per cluster instead of one per metro (less spaghetti)
# needs metro_clusters.csv, written by distinctiveness.R

clusters <- read_csv(file.path(tabs, "metro_clusters.csv"), show_col_types = FALSE) |>
  mutate(cl_name = factor(cl_name, levels = unique(cl_name[order(cl)])))
cl_fill <- setNames(cluster_cols[seq_len(nlevels(clusters$cl_name))], levels(clusters$cl_name))

seas_cl <- seas_prof |>
  inner_join(clusters, by = "metro") |>
  group_by(cat, cl_name, mo) |>
  summarise(avg = mean(dev), se = sd(dev) / sqrt(n()), n_metros = n(), .groups = "drop") # each metro counts equally

p_seas_cl <- ggplot(seas_cl, aes(mo, avg, color = cl_name, fill = cl_name)) +
  geom_hline(yintercept = 0, color = "grey70", linewidth = 0.3) +
  geom_ribbon(aes(ymin = avg - 1.96 * se, ymax = avg + 1.96 * se), alpha = 0.15, color = NA) + # 95% ci across the cluster's metros
  geom_line(linewidth = 1) +
  scale_x_continuous(breaks = 1:12, labels = month.abb) +
  scale_color_manual(values = cl_fill, name = NULL) +
  scale_fill_manual(values = cl_fill, name = NULL) +
  facet_wrap(~ cat, ncol = 2, scales = "free_y") +
  guides(color = guide_legend(nrow = 2), fill = guide_legend(nrow = 2)) +
  labs(x = NULL, y = "Difference from the metro's yearly average (% of words)",
       title = "Emotion language has a mild seasonal rhythm", # draft title
       subtitle = "Average month by city cluster, 2013–2022 · bands = 95% CI across the cluster's metros",
       caption = cap_liwc) +
  plot_aes
p_seas_cl

save_fig(p_seas_cl, "seasonality_by_cluster", "wide")
# note: the older-industrial cluster has only 3 metros, so its band will be wide

# any liwc category over time, one line per cluster ----
liwc_time_cl <- function(y, title = NULL) {
  y_lab <- if (y == "Analytic") unname(liwc_names[y]) else paste0(liwc_names[y], " (% of words)")
  d_cl <- metro_m |>
    inner_join(clusters, by = "metro") |>
    group_by(cl_name, month) |>
    summarise(avg = mean(.data[[y]]), se = sd(.data[[y]]) / sqrt(n()), .groups = "drop")
  rng <- range(d_cl$avg, na.rm = TRUE)
  ggplot() +
    add_events(rng[1], rng[2]) +
    geom_ribbon(data = d_cl, aes(month, ymin = avg - 1.96 * se, ymax = avg + 1.96 * se, fill = cl_name), alpha = 0.15) +
    geom_line(data = d_cl, aes(month, avg, color = cl_name), linewidth = 0.8) +
    scale_color_manual(values = cl_fill, name = NULL) +
    scale_fill_manual(values = cl_fill, name = NULL) +
    guides(color = guide_legend(nrow = 2), fill = guide_legend(nrow = 2)) +
    coord_cartesian(clip = "off") +
    labs(x = NULL, y = y_lab,
         title = title %||% paste0(liwc_names[y], " by city cluster, monthly"),
         subtitle = "Lines = cluster averages (each metro counts equally) · bands = 95% CI",
         caption = cap_liwc) +
    plot_aes
}

liwc_time_cl("emo_anx")
liwc_time_cl("we")

# topics ----

metro_topic_m <- load_metro_topics() # metro x month x topic with n, share, label_kw, name

# should add to 100
# metro_topic_m |> group_by(metro, month) |> summarise(tot = sum(share)) |> summary()

# biggest topics overall
top_topics <- metro_topic_m |>
  group_by(topic, name) |>
  summarise(share = mean(share), .groups = "drop") |>
  arrange(desc(share))
print(top_topics, n = 20)

# biggest jump: 2020 average vs 2019 average
metro_topic_m |>
  mutate(yr = year(month)) |>
  filter(yr %in% c(2019, 2020)) |>
  group_by(topic, name, yr) |>
  summarise(share = mean(share), .groups = "drop") |>
  pivot_wider(names_from = yr, values_from = share, names_prefix = "y") |>
  mutate(change = y2020 - y2019) |>
  arrange(desc(change)) |>
  print(n = 15)

# all-metro average per topic, each metro counts equally, with a 95% ci across metros
overall_topic_m <- metro_topic_m |>
  group_by(month, topic) |>
  summarise(se = sd(share) / sqrt(n()), share = mean(share), .groups = "drop")

topic_time <- function(t, title = NULL) {
  d_t <- filter(metro_topic_m, topic == t)
  rng <- range(d_t$share, na.rm = TRUE)
  ggplot() +
    add_events(rng[1], rng[2]) +
    geom_line(data = d_t, aes(month, share, group = metro, color = metro),
              alpha = 0.35, linewidth = 0.4) +
    geom_ribbon(data = filter(overall_topic_m, topic == t),
                aes(month, ymin = share - 1.96 * se, ymax = share + 1.96 * se),
                fill = "black", alpha = 0.2) +                             # 95% ci of the average
    geom_line(data = filter(overall_topic_m, topic == t),
              aes(month, share), color = "black", linewidth = 1.2) +
    scale_color_manual(values = metro_cols) +
    coord_cartesian(clip = "off") +
    labs(x = NULL, y = "% of topic-assigned posts", color = NULL,
         title = title %||% topic_lab$name[topic_lab$topic == t],
         subtitle = "Thin lines = metros · black = average of all 30 metros, with 95% CI",
         caption = cap_topics) +
    plot_aes +
    theme(legend.position = "none")
}

p_covid <- topic_time(52)   # covid
p_prot  <- topic_time(26)   # protests
topic_time(174)             # unemployment
topic_time(116)             # cost of living / moving
# for (t in head(top_topics$topic, 25)) print(topic_time(t)) # the 25 biggest topics

save_fig(p_covid, "topic_covid_monthly", "wide")
save_fig(p_prot, "topic_protests_monthly", "wide")

# city signatures: weighted log-odds ----
# (city similarity and distinctiveness by year are in distinctiveness.R)

sig <- metro_topic_m |>
  group_by(metro, topic, name) |>
  summarise(n = sum(n), .groups = "drop") |>
  bind_log_odds(set = metro, feature = topic, n = n) # adds log_odds_weighted (a z-score)

# top 5 per metro
top_sig <- sig |>
  group_by(metro) |>
  slice_max(log_odds_weighted, n = 5) |>
  ungroup()

top_sig |> filter(metro %in% c("saltlakecity", "vegas", "neworleans", "boston"))

p_sig <- top_sig |>
  mutate(name = reorder_within(name, log_odds_weighted, metro)) |> # sort bars within each panel
  ggplot(aes(log_odds_weighted, name, fill = metro)) +
  geom_col(show.legend = FALSE) +
  scale_y_reordered() +
  scale_fill_manual(values = metro_cols) +
  facet_wrap(~ metro, scales = "free_y", ncol = 5, labeller = as_labeller(metro_names)) +
  labs(x = "How much more than other cities (weighted log-odds, z)", y = NULL,
       title = "What each city talks about more than anywhere else", # draft title
       subtitle = "Top 5 most distinctive topics per metro, 2013–2023",
       caption = cap_sig) +
  plot_aes +
  theme(axis.text.y = element_text(size = 7))

save_fig(p_sig, "signatures_bars", "tall") # too big for the plot pane

# map of signature topics ----

states <- map_data("state")

# top 3 distinctive topics per metro, leaving out place talk (148) and trolling (9)
top3 <- sig |>
  filter(!topic %in% c(148, 9)) |>
  group_by(metro) |>
  slice_max(log_odds_weighted, n = 3) |>
  ungroup()

# one label per metro: city name, then its 3 topic names
map_lab <- top3 |>
  group_by(metro) |>
  summarise(lab = paste(name, collapse = "\n"), .groups = "drop") |>
  mutate(lab = paste0(metro_names[metro], "\n", lab)) |>
  left_join(coords, by = "metro")

p_map <- ggplot() +
  geom_polygon(data = states, aes(long, lat, group = group),
               fill = "#F3EFE6", color = "white", linewidth = 0.4) +
  geom_point(data = map_lab, aes(lon, lat, color = metro), size = 3) +
  geom_label_repel(data = map_lab, aes(lon, lat, label = lab, color = metro),
                   size = 2.3, family = font, lineheight = 0.9,
                   fill = alpha("white", 0.9), label.size = 0, label.padding = unit(0.2, "lines"),
                   box.padding = 0.5, min.segment.length = 0, segment.size = 0.3,
                   max.overlaps = 50, seed = 42, show.legend = FALSE) +
  scale_color_manual(values = metro_cols, guide = "none") +
  coord_map("albers", lat0 = 29.5, lat1 = 45.5) +
  labs(title = "What each city talks about more than anywhere else", # draft title
       subtitle = "Top 3 most distinctive topics per metro, 2013–2023",
       caption = cap_sig) +
  theme_void(base_family = font) +
  theme(plot.title = element_text(size = 18, hjust = 0.5),
        plot.subtitle = element_text(size = 11, hjust = 0.5, color = "grey35"),
        plot.caption = element_text(size = 8.5, hjust = 0.5, color = "grey45"),
        plot.background = element_rect(fill = "white", color = NA))

save_fig(p_map, "signature_map", "map")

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
    geom_text_wordcloud(family = font, seed = 42, eccentricity = 1, rm_outside = TRUE) +
    scale_size_area(max_size = 6, guide = "none") +
    scale_color_manual(values = rank_cols,
                       labels = c("Most distinctive topic", "2nd", "3rd"), name = NULL) +
    facet_wrap(~ metro, ncol = 5, labeller = as_labeller(metro_names)) +
    labs(title = "Each city's signature, in its own words", # draft title
         subtitle = "Words from each metro's 3 most distinctive topics, 2013–2023",
         caption = cap_sig) +
    theme_void(base_family = font) +
    theme(strip.text = element_text(size = 11, margin = margin(b = 4)),
          plot.title = element_text(size = 18, hjust = 0.5),
          plot.subtitle = element_text(size = 11, hjust = 0.5, color = "grey35", margin = margin(b = 10)),
          plot.caption = element_text(size = 8.5, hjust = 0.5, color = "grey45"),
          plot.background = element_rect(fill = "white", color = NA),
          legend.position = "bottom",
          legend.text = element_text(size = 11),
          panel.spacing = unit(1, "lines"))
}

# preview a few metros in the pane
cloud_plot(filter(cloud, metro %in% c("saltlakecity", "vegas", "neworleans", "boston")))

save_fig(cloud_plot(cloud), "signature_clouds", "tall") # too big for the plot pane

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
  "stlouis",           -0.3,  0.9,  # up into the empty space below minneapolis/chicago
  "atlanta",            0.2, -1.3,  # down into south georgia, away from new orleans
  "charlotte",          0.5, -1.0,
  "raleigh",            1.2, -1.0,  # below baltimore, left of dc
  "washingtondc",       2.0, -1.5,  # further right, off the coast
  "baltimore",          1.8, -0.6,  # spread the northeast stack
  "philadelphia",       1.8,  0.2,
  "nyc",                1.5,  1.0,
  "boston",             1.2,  1.6,
  "dallas",             0.0,  0.9,
  "austin",            -0.8, -0.8,
  "houston",            0.6, -1.0,
  "orlando",            1.2,  0.0,  # down a little, clear of raleigh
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
    geom_text_wordcloud(family = font, seed = 42, eccentricity = 1, rm_outside = TRUE) +
    scale_size_area(max_size = max_size) +
    scale_color_manual(values = rank_cols, guide = "none") +
    labs(title = metro_names[[mt]]) +
    theme_void(base_family = font) +
    theme(plot.title = element_text(size = 9, hjust = 0.5, face = "bold"),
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
  labs(title = "What each city talks about more than anywhere else", # draft title
       subtitle = "Words from each metro's 3 most distinctive topics (blue = most distinctive, orange = 2nd, green = 3rd), 2013–2023",
       caption = cap_sig) +
  theme_void(base_family = font) +
  theme(plot.title = element_text(size = 18, hjust = 0.5),
        plot.subtitle = element_text(size = 11, hjust = 0.5, color = "grey35"),
        plot.caption = element_text(size = 8.5, hjust = 0.5, color = "grey45"),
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
save_fig(p_cloud_map, "signature_cloud_map", "map")

# instagram landscape: 18 x 11 is ~1.64:1, within instagram's 1.91:1 limit, so no cropping
# 2160 x 1320 px; instagram scales it to 1080 wide
ggsave(file.path(figs, "signature_cloud_map_instagram.png"), p_cloud_ig, width = 18, height = 11, dpi = 120)
