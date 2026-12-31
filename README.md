# Reddit City Subs

Language analyses on 32 US city subreddits (2013–2023): topics adn different language features over time and across cities.

Pipeline: CSV → parquet → place-name masking (spaCy NER + LLM labels) → BERTopic (2M sample) → topic assignment for all texts → LIWC-22 at user-week → R aggregation and analysis.
