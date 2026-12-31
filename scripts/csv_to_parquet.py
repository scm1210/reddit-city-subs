import os
import sys
import polars as pl

raw_dir = "/scratch/gpfs/ENOOK/sm9518/reddit/raw"
out_dir = "/scratch/gpfs/ENOOK/sm9518/reddit/parquet"

comment_cols = ["id", "body", "author", "created_utc", "subreddit",
                "parent_id", "link_id", "score"]

submission_cols = ["id", "title", "selftext", "author", "created_utc",
                   "subreddit", "num_comments", "score", "is_self",
                   "domain", "link_flair_text", "removed_by_category", "over_18"]


def convert(filename):
    # city and kind from the file name: "Comments - TwinCities.csv"
    kind, city = filename.replace(".csv", "").split(" - ")
    kind = kind.lower()   # "comments" or "submissions"
    city = city.lower()   # "twincities"

    path = os.path.join(raw_dir, filename)

    if kind == "comments":
        df = pl.read_csv(path, columns=comment_cols, infer_schema_length=0)
        n_raw = df.height
        df = df.rename({"body": "text"})
    else:
        df = pl.read_csv(path, columns=submission_cols, infer_schema_length=0)
        n_raw = df.height
        # text = title, plus selftext when there is one
        df = df.with_columns(
            pl.when(pl.col("selftext").is_null() |
                    pl.col("selftext").is_in(["[deleted]", "[removed]"]))
              .then(pl.col("title"))
              .otherwise(pl.col("title") + "\n\n" + pl.col("selftext"))
              .alias("text")
        )
        df = df.with_columns(
            pl.col("num_comments").cast(pl.Float64, strict=False).cast(pl.Int64)
        )

    # shared columns for both types
    df = df.with_columns(
        pl.lit(city).alias("city"),
        pl.lit(kind).alias("kind"),
        pl.col("created_utc").cast(pl.Float64, strict=False).cast(pl.Int64),
        pl.col("score").cast(pl.Float64, strict=False).cast(pl.Int64),
    )

    # drop empty text
    df = df.filter(pl.col("text").is_not_null())

    os.makedirs(os.path.join(out_dir, kind), exist_ok=True)
    df.write_parquet(os.path.join(out_dir, kind, f"{city}.parquet"))

    print(f"{kind:12} {city:15} raw={n_raw:>10,}  kept={df.height:>10,}", flush=True)


# run on one file if given, otherwise all files
if len(sys.argv) > 1:
    files = [sys.argv[1]]
else:
    files = sorted(f for f in os.listdir(raw_dir) if f.endswith(".csv"))

for f in files:
    convert(f)