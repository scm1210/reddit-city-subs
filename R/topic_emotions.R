source("R/setup.R") # packages, theme, names, colors, captions, topic_lab, save_fig

# emotional profile of topics (DLATK-style)
# reads the person-month topic x liwc correlations made on della (aggregate table only)
# titles marked "draft title" are placeholders: rewrite them in your own words

res <- read_parquet(file.path(tabs, "topic_liwc_cor.parquet")) # topic, cat, r, p, p_bh, n_units, N
tw  <- read_parquet(file.path(tabs, "topic_words.parquet"))    # topic, rank, word, weight

# categories to show, in display order
cats_show <- c("emo_anger", "emo_anx", "emo_sad", "emo_pos", "we", "i")
cat_lab   <- liwc_names[cats_show]                   # display names, same order
cat_fill  <- setNames(cat_cols[cats_show], cat_lab)  # colors keyed by display name

# 95% ci for each r (fisher z); with ~2.9M person-months these are very narrow
res <- res |>
  mutate(lo = tanh(atanh(r) - 1.96 / sqrt(N - 3)),
         hi = tanh(atanh(r) + 1.96 / sqrt(N - 3)))

n_pm <- format(round(unique(res$N) / 1e6, 1), nsmall = 1)
cap_te <- paste0(cap_liwc, "\nr across ", n_pm, "M person-months with 95% CIs; all shown significant after Benjamini–Hochberg correction")

# top topics per category ----

top_te <- res |>
  filter(cat %in% cats_show,
         topic != 148,          # place-talk artifact
         p_bh < .05) |>         # benjamini-hochberg corrected
  group_by(cat) |>
  slice_max(r, n = 5, with_ties = FALSE) |>
  mutate(col_rank = row_number()) |>
  ungroup() |>
  left_join(topic_lab, by = "topic") |>
  mutate(cat_name = factor(liwc_names[cat], levels = cat_lab)) |>
  arrange(cat_name, col_rank) |>
  mutate(cell = paste0(cat_name, " · ", name, "\nr = ", sprintf("%.3f", r), " [", sprintf("%.3f", lo), ", ", sprintf("%.3f", hi), "]"),
         cell = factor(cell, levels = unique(cell)))  # keeps rows = categories

top_te |> select(cat_name, topic, name, r) |> print(n = 30)

# word clouds: one per topic, one row per category ----

cloud_te <- top_te |>
  inner_join(filter(tw, rank <= 12), by = "topic", relationship = "many-to-many") |>
  group_by(cell) |>
  mutate(size = sqrt(weight / max(weight))) |> # scale within topic; sqrt keeps smaller words readable
  ungroup()

te_cloud_plot <- function(dat) {
  ggplot(dat, aes(label = word, size = size, color = cat_name)) +
    geom_text_wordcloud(family = font, seed = 42, eccentricity = 1, rm_outside = TRUE) +
    scale_size_area(max_size = 6, guide = "none") +
    scale_color_manual(values = cat_fill, guide = "none") +
    facet_wrap(~ cell, ncol = 5) +
    labs(title = "Anger lives in arguments about identity; warmth lives in recommendations", # draft title
         subtitle = "Top 5 topics for each emotion and pronoun category, 2013–2023",
         caption = cap_te) +
    theme_void(base_family = font) +
    theme(strip.text = element_text(size = 9, margin = margin(b = 4), lineheight = 1),
          plot.title = element_text(size = 18, hjust = 0.5),
          plot.subtitle = element_text(size = 11, hjust = 0.5, color = "grey35", margin = margin(b = 12)),
          plot.caption = element_text(size = 8.5, hjust = 0.5, color = "grey45"),
          plot.background = element_rect(fill = "white", color = NA),
          panel.spacing = unit(1, "lines"))
}

# preview one category in the pane (all 30 are too big)
te_cloud_plot(filter(cloud_te, cat == "emo_anger"))

save_fig(te_cloud_plot(cloud_te), "topic_emotion_clouds", "tall")

# bar version: easier to read, good for the blog ----

top_bars <- res |>
  filter(cat %in% cats_show, topic != 148, p_bh < .05) |>
  group_by(cat) |>
  slice_max(r, n = 8, with_ties = FALSE) |>
  ungroup() |>
  left_join(topic_lab, by = "topic") |>
  mutate(cat_name = factor(liwc_names[cat], levels = cat_lab),
         name = reorder_within(name, r, cat_name)) # sort bars within each panel

p_te_bars <- ggplot(top_bars, aes(r, name, fill = cat_name)) +
  geom_col(show.legend = FALSE) +
  geom_errorbar(aes(xmin = lo, xmax = hi), width = 0.35, linewidth = 0.4, color = "grey20", orientation = "y") + # 95% ci
  scale_y_reordered() +
  scale_x_continuous(expand = expansion(mult = c(0, 0.05))) + # bars start at the axis
  scale_fill_manual(values = cat_fill) +
  facet_wrap(~ cat_name, scales = "free_y", ncol = 2) +
  labs(x = "Correlation with how much a person talks about the topic (r)", y = NULL,
       title = "Anger lives in arguments about identity; warmth lives in recommendations", # draft title
       subtitle = "Top 8 topics for each emotion and pronoun category, 2013–2023",
       caption = cap_te) +
  plot_aes +
  theme(strip.text = element_text(size = 13),
        axis.text.y = element_text(size = 9))

# too wide for the plot pane with the long names; open the png
save_fig(p_te_bars, "topic_emotion_bars", "square")