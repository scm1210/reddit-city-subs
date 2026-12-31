import polars as pl

out_dir = "/scratch/gpfs/ENOOK/sm9518/reddit/outputs"
ents = pl.read_parquet(f"{out_dir}/ner_parts/*.parquet")

ents = (
    ents.sort("n_docs", descending=True)
    .group_by(["city", "entity"])
    .agg(
        pl.col("n_docs").sum(),
        pl.col("label").first(),
        pl.col("examples").first(),
    )
)

ents = ents.with_columns(pl.col("n_docs").sum().over("entity").alias("total_docs"))
ents = ents.with_columns((pl.col("n_docs") / pl.col("total_docs")).alias("city_share"))
ents = ents.filter(pl.col("n_docs") >= 5).sort(["city", "n_docs"], descending=[False, True])

ents.write_csv(f"{out_dir}/ner_candidates.csv")
print("Candidates:", f"{ents.height:,}")
print(ents.select(["city", "label", "entity", "n_docs", "city_share"]).head(30))