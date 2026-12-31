import os
import polars as pl

BASE = "/scratch/gpfs/ENOOK/sm9518/reddit"
ASSIGN = f"{BASE}/outputs/topics/nn15_nc5_mcs500_ms10/assignments"
KEY = f"{BASE}/outputs/userweek_key"
OUT_TOP = f"{BASE}/outputs/uw_topics"
OUT_KEY = f"{BASE}/outputs/userweek_key_anon"
CUTOFF = 0.40

METRO = {"newyorkcity": "nyc", "twincities": "minneapolis_stpaul", "minneapolis": "minneapolis_stpaul"}


def run_city(city):
    a = pl.read_parquet(f"{ASSIGN}/{city}.parquet")
    key = pl.read_parquet(f"{KEY}/{city}.parquet")

    if a.schema["created_utc"].is_integer():
        a = a.with_columns(pl.from_epoch("created_utc", time_unit="s").alias("ts"))
    else:
        a = a.with_columns(pl.col("created_utc").cast(pl.Datetime).alias("ts"))

    a = a.with_columns(
        pl.col("ts").dt.truncate("1w").dt.date().alias("week"),
        pl.col("ts").dt.truncate("1mo").dt.date().alias("month"),
        pl.when(pl.col("sim") >= CUTOFF).then(pl.col("topic")).otherwise(-1).alias("topic"),
    )

    key = key.with_columns(pl.col("week").cast(pl.Date), pl.col("month").cast(pl.Date))

    j = a.join(key.select("uw_id", "author", "week", "month"),
               on=["author", "week", "month"], how="left")

    unmatched = j.filter(pl.col("uw_id").is_null()).height
    print(f"{city}: {a.height:,} texts, unmatched = {unmatched:,}")

    mix = (j.filter(pl.col("uw_id").is_not_null())
             .group_by("uw_id", "topic")
             .agg(pl.len().alias("n"))
             .sort("uw_id", "topic"))
    mix.write_parquet(f"{OUT_TOP}/{city}.parquet")

    anon = (key.with_columns(
                pl.col("author").hash(seed=42).alias("author_id"),
                pl.lit(METRO.get(city, city)).alias("metro"))
              .select("uw_id", "author_id", "city", "metro", "week", "month", "n_texts", "n_words"))
    anon.write_parquet(f"{OUT_KEY}/{city}.parquet")


def main():
    os.makedirs(OUT_TOP, exist_ok=True)
    os.makedirs(OUT_KEY, exist_ok=True)
    cities = sorted(f.replace(".parquet", "") for f in os.listdir(KEY))
    task = os.environ.get("SLURM_ARRAY_TASK_ID")
    if task is not None:
        cities = [cities[int(task)]]
    for city in cities:
        run_city(city)


if __name__ == "__main__":
    main()
