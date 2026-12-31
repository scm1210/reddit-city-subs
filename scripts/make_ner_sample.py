import os
import polars as pl

pq_dir = "/scratch/gpfs/ENOOK/sm9518/reddit/parquet"
out_dir = "/scratch/gpfs/ENOOK/sm9518/reddit/outputs"

n_per_city = 25000
cols = ["id", "city", "kind", "author", "created_utc", "text"]

cities = sorted(f.replace(".parquet", "") for f in os.listdir(f"{pq_dir}/comments"))

samples = []
for city in cities:
    # pool comments and submissions for this subreddit
    com = pl.read_parquet(f"{pq_dir}/comments/{city}.parquet", columns=cols)
    sub = (pl.read_parquet(f"{pq_dir}/submissions/{city}.parquet",
                           columns=cols + ["removed_by_category"])
             .filter(pl.col("removed_by_category").is_null())
             .drop("removed_by_category"))
    df = pl.concat([com, sub])

    # same 15-word minimum as the rest of the project
    df = df.filter(pl.col("text").str.count_matches(r"\S+") >= 15)

    samples.append(df.sample(n=n_per_city, seed=42))
    print(f"{city:15} pool={df.height:>10,}  sampled={n_per_city:,}", flush=True)

sample = pl.concat(samples)
sample.write_parquet(f"{out_dir}/ner_sample.parquet")
print("Total sampled:", f"{sample.height:,}")