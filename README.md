# reddit-city-subs

What do people in different cities talk about, and what does that say about them?
This repo holds the code behind a side project that maps the "language signatures"
of 30 US metro areas from a decade of city-subreddit posts (2013–2023, ~78.5M posts
and comments). It builds on the data from Mesquiti et al. (2025, *Scientific Reports*).

Write-up: TODO link to the blog post

**No data are included.** 

## Where things run

| Stage | Where | Language |
|---|---|---|
| Data prep, place-name masking, topic modeling | Princeton's Della cluster (Slurm, GPUs) | Python |
| LIWC scoring | Mac (LIWC-22 command-line tool) | — |
| Aggregation, stats, figures | Mac, then Della for the big joins | R |

Each cluster step is a `.py` script with a matching `.sh` Slurm job.

## Pipeline, in order

### 1. Data prep (`scripts/`)

| Script | What it does |
|---|---|
| `csv_to_parquet.py/.sh` | Converts the 64 raw CSVs to Parquet, one file per city |
| `descriptives.py` | Counts posts, people, and words; who-writes-how-much |

### 2. Hiding place names (`scripts/`)

| Script | What it does |
|---|---|
| `make_ner_sample.py` | Draws a 25,000-post sample per city for name finding |
| `ner_city.py/.sh`, `ner_sample_candidate.sh` | Runs spaCy named-entity recognition per city |
| `ner_candidates.py`, `ner_merge.py` | Collects and merges candidate names (17,937) |
| `annotate.py/.sh` | Has open LLMs (via vLLM) label each candidate |
| `score_pilot.py` | Scores the models against hand codes (best: 96% agreement) |
| `join_annotations.py` | Builds the final mask list (10,005 names) |
| `apply_mask.py/.sh` | Replaces names with `[PLACE]`, `[ORG]`, `[TEAM]` |

### 3. Topics (`scripts/`)

| Script | What it does |
|---|---|
| `make_topic_sample.py` | 2M-post sample balanced by city and year, max 50 posts per person |
| `embed_sample.py/.sh` | Embeds the sample with `all-mpnet-base-v2` |
| `fit_topics.py/.sh` | Fits BERTopic (UMAP + HDBSCAN on GPU): 259 topics |
| `update_keywords.py` | Refreshes topic keywords after fitting |
| `gemma_topic_labels.py/.sh` | Names each topic with Gemma 4 |
| `assign_topics.py/.sh` | Assigns all 45.7M posts to the nearest topic (cosine ≥ 0.40) |
| `aggregate_topics.py` | Topic counts by metro × month |
| `check_leakage.py` | Checks that no topic is just one city's place names |

### 4. Language (LIWC) and joins

| Script | What it does |
|---|---|
| `scripts/export_liwc.py/.sh` | Builds person-week documents for LIWC (hashed IDs only) |
| *(Mac)* LIWC-22 CLI | Scores each city's documents |
| `R/load_liwc.R` + `scripts/load_liwc.sh` | Aggregates LIWC to metro × week/month, weighting people equally |
| `scripts/export_uw_topics.py/.sh` | Exports person-level topic mixes (hashed IDs) |
| `R/topic_liwc.R` + `scripts/topic_liwc.sh` | Topic × LIWC correlations over 2.9M person-months |
| `scripts/brfss_metros.py` | CDC BRFSS metro health estimates (exploratory) |

### 5. Analysis and figures (`R/`, run from the repo root)

Every script starts with `source("R/setup.R")`, so run them from the top of the repo.

| Script | What it does |
|---|---|
| `setup.R` | Packages, theme, names, colors, captions, `save_fig()` |
| `distinctiveness.R` | City similarity, clusters, Jensen–Shannon distinctiveness, resampling. **Run first**: it writes `metro_clusters.csv` |
| `explore.R` | LIWC trends, seasonality, topic trends, city signatures, maps, word clouds |
| `topic_emotions.R` | Topic × emotion bars and clouds |
| `animate.R` | Animated GIFs (heatmap by year, distinctiveness, LIWC over time) |

## Packages

- **Python:** polars, spaCy, vLLM, sentence-transformers, BERTopic, RAPIDS cuML
- **R** (loaded with `pacman`): tidyverse, arrow, tidylo, tidytext, ggrepel,
  ggwordcloud, maps, NatParksPalettes, gganimate
## License

The code is released under the [MIT License](LICENSE). The data are not included
and are not covered by this license.
