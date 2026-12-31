import polars as pl

ann_dir = "/scratch/gpfs/ENOOK/sm9518/reddit/outputs/annotations"

gemma = pl.read_parquet(f"{ann_dir}/gemma-4-31B-it__place_v1.parquet")
qwen = pl.read_parquet(f"{ann_dir}/Qwen3.5-27B__place_v1.parquet")

m = gemma.select(
    "cand_id", "city", "entity",
    pl.col("llm_label").alias("gemma"),
    pl.col("prob").alias("gemma_prob"),
).join(
    qwen.select("cand_id", pl.col("llm_label").alias("qwen")),
    on="cand_id",
)

print("Gemma rows:", gemma.height, " Qwen rows:", qwen.height, " joined:", m.height)

# which token replaces each kind of entity in the text
token_map = {
    "local_place": "[PLACE]",
    "regional_place": "[PLACE]",
    "sports_team": "[TEAM]",
    "local_org": "[ORG]",
}

m = m.with_columns(
    pl.col("gemma").alias("final_label"),                                     # Gemma's label is final
    pl.col("gemma").replace_strict(token_map, default=None).alias("mask_token"),
    (pl.col("gemma") != "not_place").alias("gemma_mask"),                     # would Gemma mask it?
    (pl.col("qwen") != "not_place").alias("qwen_mask"),                       # would Qwen mask it?
)

print(m["mask_token"].value_counts().sort("count", descending=True))

# add snippets and mention counts back in, so you can judge each case
cands = pl.read_csv("/scratch/gpfs/ENOOK/sm9518/reddit/outputs/ner_candidates.csv",
                    columns=["city", "entity", "n_docs", "examples"])
m = m.join(cands, on=["city", "entity"], how="left")

# only the disagreements that change whether something gets masked
review = (
    m.filter(pl.col("gemma_mask") != pl.col("qwen_mask"))
    .select("cand_id", "city", "entity", "n_docs", "gemma", "qwen", "examples")
    .with_columns(pl.lit("").alias("my_label"))            # blank column for your decision
    .sort("n_docs", descending=True)                         # most-mentioned first
)

review.write_csv(f"{ann_dir}/review_mask_disagreements.csv")
print("Mask-decision disagreements:", review.height,
      f"({review.height / m.height:.1%} of candidates)")

# final mask list: one row per (city, name) to mask in that city's subreddit
mask_list = (
    m.filter(pl.col("mask_token").is_not_null())
    .select(
        "city",
        "entity",
        pl.col("entity").str.to_lowercase().alias("entity_key"),   # for case-insensitive matching
        "final_label",
        "mask_token",
        "n_docs",
    )
    .sort(["city", "n_docs"], descending=[False, True])
)

mask_list.write_parquet(f"{ann_dir}/mask_list_v1.parquet")
print("Names to mask:", f"{mask_list.height:,}")

with pl.Config(tbl_rows=40):
    print(mask_list.group_by("city").len().sort("len"))