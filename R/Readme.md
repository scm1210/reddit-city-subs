## Analysis scripts

Two stages: heavy NLP in Python on Princeton's Della cluster (`scripts/`), then aggregation and figures in R (`R/`). Usernames and Reddit text never leave the cluster; everything in `r_tables/` is aggregated (metro × time, or topic × category).

### Della: Python and Slurm (`scripts/`)

| Script | Does | Reads | Writes |
|---|---|---|---|
| `csv_to_parquet.py` | Converts the raw CSVs and builds one `text` column | raw CSVs | `parquet/{comments,submissions}/{city}.parquet` |
| `descriptives.py` | Volume by month, posting concentration, length cutoffs | parquet | `outputs/*.csv` |
| `make_ner_sample.py`, `ner_city.py`, `ner_merge.py` | Finds candidate place names with spaCy | parquet | `outputs/ner_candidates.csv` |
| `annotate.py`, `merge_labels.py` | Labels candidates with LLMs (Gemma primary, Qwen second opinion) | candidates, prompt | `outputs/annotations/mask_list_v1.parquet` |
| `apply_mask.py` | Replaces place names with [PLACE], [ORG], [TEAM] | parquet, mask list | `parquet/masked/{city}.parquet` |
| `make_topic_sample.py`, `embed_sample.py` | Draws the balanced 2M-text sample and embeds it | masked parquet | `outputs/topic_sample*.{parquet,npy}` |
| `fit_topics.py`, `update_keywords.py` | Fits BERTopic on GPU (cuML) and cleans the keywords | sample embeddings | `outputs/topics/<run>/` |
| `assign_topics.py` | Assigns all 45.7M texts to the nearest topic | masked parquet, centroids | `outputs/topics/<run>/assignments/` |
| `aggregate_topics.py` | Topic shares by city × month and week | assignments | `r_tables/topic_city_{month,week}.parquet` |
| `export_liwc.py` | One document per person × week for LIWC (no usernames) | parquet | `outputs/liwc_input_week/`, `outputs/userweek_key/` |
| `export_uw_topics.py` | Topic mix per LIWC document; hashed author IDs | assignments, key | `outputs/uw_topics/`, `outputs/userweek_key_anon/` |
| `brfss_metros.py` | Maps metros to CDC BRFSS names; pulls 9 measures | BRFSS SMART csv | `r_tables/brfss_metro_measures.parquet` |
| `gemma_topic_labels.py` | Names each topic with Gemma | topic words, examples | `r_tables/topic_labels_gemma.csv` |

LIWC-22 itself ran on a Mac with the LIWC-22 command-line tool, one city at a time.

### R (`R/`)

| Script | Runs on | Does | Writes |
|---|---|---|---|
| `setup.R` | either | Packages, paths, theme, display names, colors, captions, events, `save_fig()`; every script sources it | — |
| `load_liwc.R` | Della | LIWC % → counts → person-weeks/months (≥25 words) → metro averages, each person weighted equally | `r_tables/liwc_metro_{week,month}.parquet` |
| `topic_liwc.R` | Della | Topic × LIWC correlations across 2.9M person-months | `r_tables/topic_liwc_cor.parquet` |
| `explore.R` | Mac | LIWC trends, LIWC × BRFSS, topic trends, city signatures, signature maps and word clouds | figures |
| `distinctiveness.R` | Mac | Metro similarity clusters, distinctiveness by year (JSD), equal-sample-size check | figures |
| `topic_emotion.R` | Mac | Which topics carry which emotions | figures |

Run order: the Della scripts above, then `load_liwc.R` and `topic_liwc.R` on Della, then copy `r_tables/` to the Mac and run `explore.R`, `distinctiveness.R`, and `topic_emotion.R`.