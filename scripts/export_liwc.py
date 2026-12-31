import os
import polars as pl

base_dir = "/scratch/gpfs/ENOOK/sm9518/reddit"
masked_dir = f"{base_dir}/parquet/masked"
csv_dir = f"{base_dir}/outputs/liwc_input_week"
key_dir = f"{base_dir}/outputs/userweek_key"
min_words = 1      # keep every piece; apply the 25-word rule later, after combining


def main():
    os.makedirs(csv_dir, exist_ok=True)
    os.makedirs(key_dir, exist_ok=True)

    cities = sorted(f.replace(".parquet", "") for f in os.listdir(masked_dir))
    city = cities[int(os.environ["SLURM_ARRAY_TASK_ID"])]

    df = pl.read_parquet(f"{masked_dir}/{city}.parquet",
                         columns=["city", "author", "created_utc", "text"])
    df = df.with_columns(
        pl.from_epoch("created_utc", time_unit="s").dt.truncate("1w").alias("week"),    # Monday of the week
        pl.from_epoch("created_utc", time_unit="s").dt.truncate("1mo").alias("month"),  # first of the month
        pl.col("text").str.replace_all(r"\s+", " "),      # flatten line breaks
    )

    # one document per user x week x month: a week that straddles two months
    # becomes two pieces, so weekly and monthly totals both add up exactly later
    uw = (
        df.group_by(["city", "author", "week", "month"])
        .agg(
            pl.col("text").str.join(" ").alias("text"),
            pl.len().alias("n_texts"),
        )
        .with_columns(pl.col("text").str.count_matches(r"\S+").alias("n_words"))
        .filter(pl.col("n_words") >= min_words)
        .sort(["author", "week", "month"])
        .with_row_index("row")
        .with_columns((pl.lit(city + "_") + pl.col("row").cast(pl.String)).alias("uw_id"))
        .drop("row")
    )

    uw.select("uw_id", "text").write_csv(f"{csv_dir}/{city}.csv")
    uw.select("uw_id", "city", "author", "week", "month", "n_texts", "n_words").write_parquet(
        f"{key_dir}/{city}.parquet")

    print(f"{city}: {uw.height:,} user-week pieces", flush=True)


if __name__ == "__main__":
    main()