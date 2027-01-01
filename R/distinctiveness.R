source("R/setup.R") # packages, theme, names, colors, captions, save_fig

# how distinctive is each metro's conversation, and are cities becoming more alike?
# titles marked "draft title" are placeholders: rewrite them in your own words

metro_topic_m <- load_metro_topics() # metro x month x topic with n, share, name

# city similarity ----

# metro x topic shares, pooled 2013-2023
prof <- metro_topic_m |>
  group_by(metro, topic) |>
  summarise(n = sum(n), .groups = "drop") |>
  group_by(metro) |>
  mutate(share = n / sum(n)) |>
  ungroup() |>
  filter(topic != 148) |> # place-talk artifact tracks masking, not content
  select(-n) |>
  pivot_wider(names_from = topic, values_from = share, values_fill = 0)

m <- scale(as.matrix(prof[, -1])) # z-score each topic across metros so big common topics don't dominate
rownames(m) <- prof$metro

metro_r <- cor(t(m))                                       # metro x metro similarity
hc <- hclust(as.dist(1 - metro_r), method = "average")     # cluster on distance = 1 - r
plot(hc, main = "Metros clustered by topic profile", xlab = "", sub = "")

# how many clusters? average silhouette width for k = 2 to 8 (higher = cleaner clusters)
sil <- map_dbl(2:8, \(kk) mean(cluster::silhouette(cutree(hc, k = kk), as.dist(1 - metro_r))[, "sil_width"]))
tibble(k = 2:8, silhouette = round(sil, 3))

# who's in each cluster at a few k's (singletons = one-metro clusters)
for (kk in 3:5) {
  cat("\nk =", kk, "\n")
  cutree(hc, k = kk) |> enframe("metro", "cluster") |> mutate(metro = metro_names[metro]) |>
    group_by(cluster) |> summarise(metros = paste(metro, collapse = ", ")) |> print()
}

# cut the tree into k clusters; check the boxes on the dendrogram and change k if needed
k <- 4 # pick from the silhouette table and the lists above
rect.hclust(hc, k = k, border = "red")

ord <- hc$labels[hc$order] # metro order along the heatmap axes
n_m <- length(ord)

# cluster membership, renumbered top to bottom along the diagonal
clus <- tibble(metro = names(cutree(hc, k = k)), cluster = cutree(hc, k = k)) |>
  mutate(pos = match(metro, ord))

blocks <- clus |>
  group_by(cluster) |>
  summarise(lo = min(pos), hi = max(pos), .groups = "drop") |> # clusters are contiguous in tree order
  arrange(lo) |>
  mutate(cl = row_number())

clus <- clus |> left_join(select(blocks, cluster, cl), by = "cluster")
clus |> arrange(pos) |> print(n = 30) # look at who's in each cluster, then name them below

# names for the cluster labels: replace with your own once you see who's in each
# (in order down the diagonal, matching cl in the printout above)
cl_names <- paste("Cluster", seq_len(k))
# names used on the pipeline page for k = 4 (check they still match the printout):
# cl_names <- c("Texas and the Gulf", "Sun Belt and interior growth", "Older industrial", "Big coastal and northern")
blocks <- blocks |> mutate(cl_name = cl_names[cl])

# save cluster membership so other scripts can group metros by cluster (aggregate, no users)
clus |>
  left_join(select(blocks, cl, cl_name), by = "cl") |>
  select(metro, cl, cl_name) |>
  write_csv(file.path(tabs, "metro_clusters.csv"))

# heatmap in cluster order, with a box around each cluster
sim_long <- as_tibble(metro_r, rownames = "a") |>
  pivot_longer(-a, names_to = "b", values_to = "r") |>
  mutate(x = match(a, ord), y = match(b, ord)) # numeric positions so boxes and labels line up

p_sim <- ggplot() +
  geom_tile(data = sim_long, aes(x, y, fill = r)) +
  scale_fill_gradient2(low = "#2166AC", mid = "white", high = "#B2182B", midpoint = 0,
                       name = "Similarity (r)") +
  geom_rect(data = blocks, aes(xmin = lo - 0.5, xmax = hi + 0.5, ymin = lo - 0.5, ymax = hi + 0.5),
            fill = NA, color = "black", linewidth = 0.8) +
  geom_text_repel(data = blocks, aes(x = n_m + 0.6, y = (lo + hi) / 2, label = cl_name),
                  hjust = 0, direction = "y", nudge_x = 0.8, segment.size = 0.3,
                  size = 3.5, family = font, seed = 42) + # spreads labels so they don't overlap
  scale_x_continuous(breaks = 1:n_m, labels = metro_names[ord], expand = c(0, 0)) +
  scale_y_continuous(breaks = 1:n_m, labels = metro_names[ord], expand = c(0, 0)) +
  coord_fixed(clip = "off") +
  labs(x = NULL, y = NULL,
       title = "Which metros talk alike?", # draft title
       subtitle = "Correlation between metros' topic mixes, 2013–2023; boxes = clusters",
       caption = cap_topics) +
  plot_aes +
  theme(axis.text = element_text(size = 8),                 # 30 names need small text
        axis.text.x = element_text(angle = 90, hjust = 1, vjust = 0.5),
        axis.line = element_blank(), axis.ticks = element_blank(),
        legend.position = "right",                          # legend beside, not under, the square
        plot.margin = margin(10, 130, 10, 10))              # room on the right for cluster names

save_fig(p_sim, "metro_similarity", "square") # don't print in the pane; open the png

# distinctiveness by year (jensen-shannon divergence) ----

# jensen-shannon divergence: distance between two distributions (0 = identical)
jsd <- function(p, q) {
  mid <- (p + q) / 2
  kl <- function(a, b) sum(ifelse(a > 0, a * log2(a / b), 0))
  0.5 * kl(p, mid) + 0.5 * kl(q, mid)
}

yr_prof <- metro_topic_m |>
  mutate(yr = year(month)) |>
  filter(yr <= 2022) |> # 2023 is only 3 months
  group_by(metro, yr, topic) |>
  summarise(n = sum(n), .groups = "drop") |>
  group_by(metro, yr) |>
  mutate(p = n / sum(n)) |>        # metro's topic mix that year
  group_by(yr, topic) |>
  mutate(q = mean(p)) |>           # all-metro average mix that year
  ungroup()

distinct_yr <- yr_prof |>
  group_by(metro, yr) |>
  summarise(jsd = jsd(p, q), .groups = "drop")

# average by year, and change vs 2019
distinct_yr |>
  group_by(yr) |>
  summarise(mean_jsd = mean(jsd), sd = sd(jsd)) |>
  mutate(change_vs_2019 = round(mean_jsd / mean_jsd[yr == 2019] - 1, 3))

# most and least distinctive metros overall
distinct_yr |> group_by(metro) |> summarise(jsd = mean(jsd)) |> arrange(desc(jsd)) |> print(n = 30)

# plot: one line per metro, black = all-metro average with its 95% ci
# the band is built inside the function, so every jsd plot gets one
jsd_plot <- function(dat, y, title, subtitle) {
  avg <- dat |>
    group_by(yr) |>
    summarise(avg = mean(.data[[y]]), se = sd(.data[[y]]) / sqrt(n()), .groups = "drop") |>
    mutate(lo = avg - 1.96 * se, hi = avg + 1.96 * se)      # 95% ci across the 30 metros
  print(avg)                                                  # check: the band's numbers

  ggplot() +
    annotate("rect", xmin = 2019.5, xmax = 2020.5, ymin = -Inf, ymax = Inf,  # shade 2020
             fill = "grey50", alpha = 0.12) +
    annotate("text", x = 2020, y = max(dat[[y]]), label = "COVID-19",
             vjust = -0.5, size = 3, color = "grey25", family = font) +
    geom_line(data = dat, aes(yr, .data[[y]], group = metro, color = metro), alpha = 0.35) +
    geom_ribbon(data = avg, aes(x = yr, ymin = lo, ymax = hi),  # 95% ci, drawn over the metro lines
                fill = "grey20", alpha = 0.35) +
    geom_line(data = avg, aes(yr, avg), color = "black", linewidth = 0.9) +
    geom_text_repel(data = filter(dat, yr == 2022), # label each line at its last point
                    aes(yr, .data[[y]], label = metro_names[metro], color = metro),
                    hjust = 0, nudge_x = 0.3, direction = "y", # push right, spread up/down only
                    segment.alpha = 0.4, size = 3, family = font, max.overlaps = 50) +
    scale_color_manual(values = metro_cols) +
    scale_x_continuous(breaks = 2013:2022, expand = expansion(mult = c(0.02, 0.2))) + # room on the right
    coord_cartesian(clip = "off") +
    labs(x = NULL, y = "Distance from the average city's topic mix (JSD)", color = NULL,
         title = title, subtitle = subtitle, caption = cap_topics) +
    plot_aes +
    theme(legend.position = "none")
}

p_jsd <- jsd_plot(distinct_yr, "jsd",
                  title = "COVID-19 briefly made every city sound the same", # draft title
                  subtitle = "Higher = more distinctive · thin lines = metros · black = average, with 95% CI")

save_fig(p_jsd, "distinctiveness_by_year", "wide")

# robustness: does sample size drive distinctiveness? ----

# smaller metro-years have noisier topic mixes, which look more distinctive
vol <- yr_prof |> group_by(metro, yr) |> summarise(n = sum(n), .groups = "drop")

distinct_yr |>
  left_join(vol, by = c("metro", "yr")) |>
  summarise(r_jsd_size = cor(jsd, log(n)))

# fix: resample every metro-year to the same number of texts, recompute jsd, repeat 100 times
target <- min(vol$n) # smallest metro-year sets the sample size
target
# if target is tiny, use a fixed size instead and drop smaller metro-years:
# target <- 20000; vol <- filter(vol, n >= target); yr_prof <- semi_join(yr_prof, vol, by = c("metro", "yr"))

n_reps <- 100 # enough resamples for a 95% interval

jsd_reps <- map_dfr(1:n_reps, \(rep) {
  set.seed(rep)
  yr_prof |>
    group_by(metro, yr) |>
    mutate(n_s = as.vector(rmultinom(1, size = target, prob = n)), # resample to equal size
           p = n_s / target) |>
    group_by(yr, topic) |>
    mutate(q = mean(p)) |>
    group_by(metro, yr) |>
    summarise(jsd = jsd(p, q), .groups = "drop") |>
    mutate(rep = rep)
})

# average over resamples, per metro-year
jsd_sub <- jsd_reps |>
  group_by(metro, yr) |>
  summarise(jsd_eq = mean(jsd), .groups = "drop")

# check: how much the all-metro average moves across the 100 resamples (usually very little)
band_eq <- jsd_reps |>
  group_by(yr, rep) |>
  summarise(avg = mean(jsd), .groups = "drop") |>
  group_by(yr) |>
  summarise(lo = quantile(avg, 0.025), hi = quantile(avg, 0.975), .groups = "drop")
band_eq

# compare with the original
comp <- distinct_yr |> left_join(jsd_sub, by = c("metro", "yr"))

comp |> summarise(r = cor(jsd, jsd_eq))                    # same story?

comp |>                                                    # does the 2020 dip hold?
  group_by(yr) |>
  summarise(jsd_eq = mean(jsd_eq)) |>
  mutate(change_vs_2019 = round(jsd_eq / jsd_eq[yr == 2019] - 1, 3))

comp |>                                                    # who moved?
  group_by(metro) |>
  summarise(jsd = mean(jsd), jsd_eq = mean(jsd_eq)) |>
  mutate(rank = rank(-jsd), rank_eq = rank(-jsd_eq), moved = rank - rank_eq) |>
  arrange(rank_eq) |>
  print(n = 30)

p_jsd_eq <- jsd_plot(comp, "jsd_eq",
                     title = "COVID-19 briefly made every city sound the same", # draft title
                     subtitle = paste0("Every metro-year resampled to ", format(target, big.mark = ","),
                                       " posts (100 resamples) · black = average, with 95% CI"))

save_fig(p_jsd_eq, "distinctiveness_by_year_equal_n", "wide")

# distinctiveness map ----
# each metro's average distinctiveness (equal-size version, so small subs aren't inflated)

states <- map_data("state")

jsd_map <- comp |>
  group_by(metro) |>
  summarise(jsd = mean(jsd_eq), .groups = "drop") |>
  left_join(coords, by = "metro")

p_jsd_map <- ggplot() +
  geom_polygon(data = states, aes(long, lat, group = group),
               fill = "#F3EFE6", color = "white", linewidth = 0.4) +
  geom_point(data = jsd_map, aes(lon, lat, color = jsd, size = jsd)) +
  geom_text_repel(data = jsd_map, aes(lon, lat, label = metro_names[metro]),
                  size = 3, family = font, color = "grey20", seed = 42,
                  min.segment.length = 0, segment.size = 0.2, max.overlaps = 50) +
  scale_color_gradient(low = "#C6DBEF", high = "#08306B", name = "Distinctiveness (JSD)") +
  scale_size(range = c(2, 9), guide = "none") +             # bigger = more distinctive
  coord_map("albers", lat0 = 29.5, lat1 = 45.5) +
  labs(title = "Las Vegas, San Francisco, and New York have the most distinctive conversations", # draft title
       subtitle = "Average distance from the typical city's topic mix, 2013–2022 (equal sample sizes)",
       caption = cap_topics) +
  theme_void(base_family = font) +
  theme(plot.title = element_text(size = 16, hjust = 0.5),
        plot.subtitle = element_text(size = 11, hjust = 0.5, color = "grey35", margin = margin(b = 6)),
        plot.caption = element_text(size = 8.5, hjust = 0.5, color = "grey45"),
        legend.position = "bottom",
        legend.key.width = unit(2.5, "lines"),
        plot.background = element_rect(fill = "white", color = NA))

save_fig(p_jsd_map, "distinctiveness_map", "map")
