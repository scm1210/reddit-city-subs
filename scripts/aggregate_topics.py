import argparse
import os
import polars as pl

base_dir = "/scratch/gpfs/ENOOK/sm9518/reddit"
run_dir = f"{base_dir}/outputs/topics/nn15_nc5_mcs500_ms10"
out_dir = f"{base_dir}/outputs/r_tables"
cutoff = 0.40                  # below this similarity, a text counts as "no topic" (-1)

# merge overlapping subreddits into metros (Phase 2 decision)
metro_map = {"newyorkcity": "nyc", "twincities": "minneapolis_stpaul", "minneapolis": "minneapolis_stpaul"}

# how each period is rounded: "1mo" -> first of the month, "1w" -> the Monday starting the week
period_rule = {"month": "1mo", "week": "1w"}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--period", choices=["month", "week"], default="month",
                        help="time unit for the tables")
    args = parser.parse_args()
    p = args.period                # also the name of the time column ("month" or "week")

    os.makedirs(out_dir, exist_ok=True)

    lf = (
        pl.scan_parquet(f"{run_dir}/assignments/*.parquet")
        .select("city", "created_utc", "topic", "sim")
        .with_columns(
            pl.from_epoch("created_utc", time_unit="s").dt.truncate(period_rule[p]).alias(p),
            pl.when(pl.col("sim") >= cutoff).then(pl.col("topic")).otherwise(-1).alias("topic"),
            pl.col("city").replace(metro_map).alias("metro"),
        )
    )

    # ----- table 1: texts per city x period x topic -----
    topic_period = (
        lf.group_by(["city", "metro", p, "topic"])
        .agg(pl.len().alias("n"))
        .collect()
    )

    # ----- table 2: totals per city x period -----
    totals = (
        topic_period.group_by(["city", "metro", p])
        .agg(
            pl.col("n").sum().alias("n_total"),
            pl.col("n").filter(pl.col("topic") == -1).sum().alias("n_no_topic"),
        )
        .with_columns((pl.col("n_no_topic") / pl.col("n_total")).alias("share_no_topic"))
        .sort(["city", p])
    )

    # each topic's share of all texts in its city-period
    topic_period = (
        topic_period.join(totals.select("city", p, "n_total"), on=["city", p])
        .with_columns((pl.col("n") / pl.col("n_total")).alias("share"))
        .sort(["city", p, "topic"])
    )

    topic_period.write_parquet(f"{out_dir}/topic_city_{p}.parquet")
    totals.write_parquet(f"{out_dir}/city_{p}_totals.parquet")

    # labels travel with the tables
    labels = pl.read_csv(f"{run_dir}/topic_labels_v2.csv")
    labels.write_csv(f"{out_dir}/topic_labels.csv")

    print(f"topic_city_{p}:", f"{topic_period.height:,}", "rows")
    print(f"city_{p}_totals:", f"{totals.height:,}", "rows")
    print("Overall share with no topic:",
          round(totals["n_no_topic"].sum() / totals["n_total"].sum(), 3))


if __name__ == "__main__":
    main()