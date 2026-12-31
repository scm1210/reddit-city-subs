# Reddit City Subs

NLP on 32 US city subreddits (2009–2023): topics, emotion, and psychological language over time and across cities.

Pipeline: CSV → parquet → place-name masking (spaCy NER + LLM labels) → BERTopic (2M sample, cuML) → topic assignment for all texts → LIWC-22 at user-week → R aggregation and analysis.

Code only. No data, usernames, Reddit text, or LIWC dictionaries are stored here.
