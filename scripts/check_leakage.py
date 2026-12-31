import argparse
import pandas as pd
import polars as pl

out_dir = "/scratch/gpfs/ENOOK/sm9518/reddit/outputs"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--run", default="nn15_nc5_mcs500_ms10",
                        help="folder name in outputs/topics/")
    parser.add_argument("--threshold", type=float, default=0.8,
                        help="flag topics where one city has at least this share")
    args = parser.parse_args()
    run_dir = f"{out_dir}/topics/{args.run}"

    dt = pl.read_parquet(f"{run_dir}/doc_topics.parquet").filter(pl.col("topic") != -1)

    # for each topic: its size, its most common city, and that city's share
    by_city = dt.group_by(["topic", "city"]).len()
    leak = (
        by_city.sort("len", descending=True)
        .group_by("topic")
        .agg(
            pl.col("len").sum().alias("size"),
            pl.col("city").first().alias("top_city"),
            (pl.col("len").first() / pl.col("len").sum()).alias("top_city_share"),
        )
        .sort("top_city_share", descending=True)
    )

    # add each topic's keywords from topic_info.csv
    info = pl.from_pandas(pd.read_csv(f"{run_dir}/topic_info.csv"))
    leak = leak.join(info.select(pl.col("Topic").alias("topic"), "Name"), on="topic", how="left")

    flagged = leak.filter(pl.col("top_city_share") >= args.threshold)
    print(f"Topics: {leak.height}   flagged (≥{args.threshold:.0%} one city): {flagged.height}")
    with pl.Config(tbl_rows=60, fmt_str_lengths=60):
        print(flagged.select("topic", "size", "top_city", "top_city_share", "Name"))

    leak.write_csv(f"{run_dir}/leakage.csv")


if __name__ == "__main__":
    main()