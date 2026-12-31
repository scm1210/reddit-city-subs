if(!require("pacman")) install.packages("pacman")
library(pacman)
pacman::p_load(tidyverse,arrow,ggwordcloud,tidytext, install = TRUE)

# emotional profile of topics (DLATK-style)
# reads the person-month topic x liwc correlations made on della (aggregate table only)

plot_aes = theme_minimal() +
  theme(
    legend.position = "bottom",
    text = element_text(size = 12, family = "Futura Medium"),
    axis.text = element_text(color = "black"),
    axis.ticks.y = element_blank(),
  )

tabs <- "~/liwc_reddit/r_tables"
figs <- "~/liwc_reddit/figures"
dir.create(figs, showWarnings = FALSE)

res    <- read_parquet(file.path(tabs, "topic_liwc_cor.parquet")) # topic, cat, r, p, p_bh, n_units, N
tw     <- read_parquet(file.path(tabs, "topic_words.parquet"))    # topic, rank, word, weight
labels <- read_csv(file.path(tabs, "topic_labels.csv"), show_col_types = FALSE)

# topic names: gemma's if they exist, keywords otherwise
gem_path <- file.path(tabs, "topic_labels_gemma.csv")
lab <- labels |> select(topic, label_kw)
if (file.exists(gem_path)) {
  lab <- lab |>
    left_join(read_csv(gem_path, show_col_types = FALSE) |> select(topic, label_gemma), by = "topic") |>
    mutate(name = coalesce(label_gemma, label_kw))
} else {
  lab <- lab |> mutate(name = label_kw)
}

# categories to show, in display order, with one color each
cats_show <- c(emo_anger = "Anger", emo_anx = "Anxiety", emo_sad = "Sadness",
               emo_pos = "Positive emotion", we = "We", i = "I")
cat_cols <- c(Anger = "#C0392B", Anxiety = "#C79A00", Sadness = "#1D6FD8",
              `Positive emotion` = "#00A862", We = "#C0562F", I = "#1B3A5C")

# top topics per category ----

top_te <- res |>
  filter(cat %in% names(cats_show),
         topic != 148,          # place-talk artifact
         p_bh < .05) |>         # benjamini-hochberg corrected
  group_by(cat) |>
  slice_max(r, n = 5, with_ties = FALSE) |>
  mutate(col_rank = row_number()) |>
  ungroup() |>
  left_join(lab, by = "topic") |>
  mutate(cat_name = factor(cats_show[cat], levels = cats_show)) |>
  arrange(cat_name, col_rank) |>
  mutate(cell = paste0(cat_name, " · ", name, "\nr = ", sprintf("%.2f", r)),
         cell = factor(cell, levels = unique(cell)))  # keeps rows = categories

top_te |> select(cat_name, topic, name, r) |> print(n = 30)

# word clouds: one per topic, one row per category ----

cloud_te <- top_te |>
  inner_join(filter(tw, rank <= 12), by = "topic", relationship = "many-to-many") |>
  group_by(cell) |>
  mutate(size = sqrt(weight / max(weight))) |> # scale within topic; sqrt keeps smaller words readable
  ungroup()

p_te_clouds <- ggplot(cloud_te, aes(label = word, size = size, color = cat_name)) +
  geom_text_wordcloud(family = "Futura Medium", seed = 42, eccentricity = 1, rm_outside = TRUE) +
  scale_size_area(max_size = 6, guide = "none") +
  scale_color_manual(values = cat_cols, guide = "none") +
  facet_wrap(~ cell, ncol = 5) +
  labs(title = "Which topics carry which emotions?",
       subtitle = "Top 5 topics for each LIWC category, by correlation with topic use across 2.9M person-months (2013–2023)") +
  theme_void() +
  theme(text = element_text(family = "Futura Medium"),
        strip.text = element_text(size = 9, margin = margin(b = 4), lineheight = 1),
        plot.title = element_text(size = 18, hjust = 0.5),
        plot.subtitle = element_text(size = 11, hjust = 0.5, color = "grey40", margin = margin(b = 12)),
        plot.background = element_rect(fill = "white", color = NA),
        panel.spacing = unit(1, "lines"))

# preview one category in the pane (all 30 are too big)
p_te_clouds %+% filter(cloud_te, cat_name == "Anger")

ggsave(file.path(figs, "topic_emotion_clouds.png"), p_te_clouds, width = 16, height = 20, dpi = 300)

# bar version: easier to read, good for the blog ----

top_bars <- res |>
  filter(cat %in% names(cats_show), topic != 148, p_bh < .05) |>
  group_by(cat) |>
  slice_max(r, n = 8, with_ties = FALSE) |>
  ungroup() |>
  left_join(lab, by = "topic") |>
  mutate(cat_name = factor(cats_show[cat], levels = cats_show),
         name = reorder_within(name, r, cat_name)) # sort bars within each panel

p_te_bars <- ggplot(top_bars, aes(r, name, fill = cat_name)) +
  geom_col(show.legend = FALSE) +
  scale_y_reordered() +
  scale_fill_manual(values = cat_cols) +
  facet_wrap(~ cat_name, scales = "free_y", ncol = 2) +
  labs(x = "Correlation with topic use (r, person-months)", y = NULL,
       title = "Which topics carry which emotions?") +
  plot_aes +
  theme(strip.text = element_text(size = 13, hjust = 0),
        axis.text.y = element_text(size = 9))
p_te_bars

ggsave(file.path(figs, "topic_emotion_bars.png"), p_te_bars, width = 12, height = 12, dpi = 300)