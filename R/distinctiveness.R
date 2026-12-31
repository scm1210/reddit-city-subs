if(!require("pacman")) install.packages("pacman")
library(pacman)
pacman::p_load(tidyverse,arrow,ggrepel,NatParksPalettes, install = TRUE)

# how distinctive is each metro's conversation, and are cities becoming more alike?
# standalone: reads the aggregate topic tables only

plot_aes = theme_minimal() +
  theme(
    legend.position = "bottom",
    legend.direction     = "horizontal",
    legend.justification = "center",
    legend.text          = element_text(size = 11, margin = margin(r = 14, l = 4)),
    legend.key.width     = unit(1.8, "lines"),
    legend.key.height    = unit(0.8, "lines"),
    legend.background    = element_rect(color = "black", fill = "white", linewidth = 0.4),
    legend.margin        = margin(t = 3, r = 6, b = 3, l = 6),
    legend.box.spacing   = unit(4, "pt"),
    text = element_text(size = 12, family = "Futura Medium"),
    axis.text = element_text(color = "black"),
    axis.ticks.y = element_blank(),
  )

tabs <- "~/liwc_reddit/r_tables"
figs <- "~/liwc_reddit/figures"
dir.create(figs, showWarnings = FALSE)

# topics by metro-month ----

topic_m <- read_parquet(file.path(tabs, "topic_city_month.parquet"))
labels  <- read_csv(file.path(tabs, "topic_labels.csv"))

metro_topic_m <- topic_m |>
  filter(topic != -1, # remove the outlier topic
         month >= as.Date("2013-01-01")) |> # 2013 is when we have a stable N for each subreddit
  group_by(metro, month, topic) |> # group by topic, month, metro
  summarise(n = sum(n), .groups = "drop") |>      # combine subreddits within a metro
  complete(nesting(metro, month), topic, fill = list(n = 0)) |> # missing = 0, only for metro-months that exist
  group_by(metro, month) |>
  mutate(share = n / sum(n) * 100) |>
  ungroup() |>
  left_join(labels, by = "topic")

# one fixed color per metro, same as the other scripts
metros <- sort(unique(metro_topic_m$metro))
metro_cols <- setNames(natparks.pals("Arches", length(metros), type = "continuous"), metros)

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

# cut the tree into k clusters; check the boxes on the dendrogram and change k if needed
k <- 5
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
cl_names <- paste("Cluster", seq_len(k))
blocks <- blocks |> mutate(cl_name = cl_names[cl])

# heatmap in cluster order, with a box around each cluster
sim_long <- as_tibble(metro_r, rownames = "a") |>
  pivot_longer(-a, names_to = "b", values_to = "r") |>
  mutate(x = match(a, ord), y = match(b, ord)) # numeric positions so boxes and labels line up

p_sim <- ggplot() +
  geom_tile(data = sim_long, aes(x, y, fill = r)) +
  scale_fill_gradient2(low = "#2166AC", mid = "white", high = "#B2182B", midpoint = 0) +
  geom_rect(data = blocks, aes(xmin = lo - 0.5, xmax = hi + 0.5, ymin = lo - 0.5, ymax = hi + 0.5),
            fill = NA, color = "black", linewidth = 0.8) +
  geom_text_repel(data = blocks, aes(x = n_m + 0.6, y = (lo + hi) / 2, label = cl_name),
                  hjust = 0, direction = "y", nudge_x = 0.8, segment.size = 0.3,
                  size = 3.5, family = "Futura Medium", seed = 42) + # spreads labels so they don't overlap
  scale_x_continuous(breaks = 1:n_m, labels = ord, expand = c(0, 0)) +
  scale_y_continuous(breaks = 1:n_m, labels = ord, expand = c(0, 0)) +
  coord_fixed(clip = "off") +
  labs(x = NULL, y = NULL, fill = "r", title = "Which metros talk alike?") +
  plot_aes +
  theme(axis.text = element_text(size = 8),                 # 30 names need small text
        axis.text.x = element_text(angle = 90, hjust = 1, vjust = 0.5),
        panel.grid = element_blank(),
        legend.position = "right",                          # legend beside, not under, the square
        plot.title = element_text(size = 15, hjust = 0.5),
        plot.margin = margin(10, 130, 10, 10))              # room on the right for cluster names

p_sim
ggsave(file.path(figs, "metro_similarity.png"), p_sim, width = 11, height = 9, dpi = 300)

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

# plot: one line per metro, black = average
jsd_plot <- function(dat, y, title) {
  ggplot() +
    geom_line(data = dat, aes(yr, .data[[y]], group = metro, color = metro), alpha = 0.35) +
    geom_line(data = dat |> group_by(yr) |> summarise(avg = mean(.data[[y]])),
              aes(yr, avg), color = "black", linewidth = 1.2) +
    geom_text_repel(data = filter(dat, yr == 2022), # label each line at its last point
                    aes(yr, .data[[y]], label = metro, color = metro),
                    hjust = 0, nudge_x = 0.3, direction = "y", # push right, spread up/down only
                    segment.alpha = 0.4, size = 3, family = "Futura Medium", max.overlaps = 50) +
    scale_color_manual(values = metro_cols) +
    scale_x_continuous(breaks = 2013:2022, expand = expansion(mult = c(0.02, 0.2))) + # room on the right
    labs(x = NULL, y = "Distance from average topic mix (JSD)", color = NULL, title = title) +
    plot_aes +
    theme(legend.position = "none")
}

p_jsd <- jsd_plot(distinct_yr, "jsd", "How distinctive is each metro's conversation?")
p_jsd
ggsave(file.path(figs, "distinctiveness_by_year.png"), p_jsd, width = 10, height = 8, dpi = 300)

# robustness: does sample size drive distinctiveness? ----

# smaller metro-years have noisier topic mixes, which look more distinctive
vol <- yr_prof |> group_by(metro, yr) |> summarise(n = sum(n), .groups = "drop")

distinct_yr |>
  left_join(vol, by = c("metro", "yr")) |>
  summarise(r_jsd_size = cor(jsd, log(n)))

# fix: resample every metro-year to the same number of texts, recompute jsd, repeat 10 times
target <- min(vol$n) # smallest metro-year sets the sample size
target
# if target is tiny, use a fixed size instead and drop smaller metro-years:
# target <- 20000; vol <- filter(vol, n >= target); yr_prof <- semi_join(yr_prof, vol, by = c("metro", "yr"))

jsd_sub <- map_dfr(1:10, \(rep) {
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
}) |>
  group_by(metro, yr) |>
  summarise(jsd_eq = mean(jsd), .groups = "drop")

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

p_jsd_eq <- jsd_plot(comp, "jsd_eq", "How distinctive is each metro's conversation? (equal sample sizes)")
p_jsd_eq
ggsave(file.path(figs, "distinctiveness_by_year_equal_n.png"), p_jsd_eq, width = 10, height = 8, dpi = 300)