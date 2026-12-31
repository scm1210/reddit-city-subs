import polars as pl

in_dir = "/scratch/gpfs/ENOOK/sm9518/reddit/parquet/comments" # load in the comments 
out_dir = "/scratch/gpfs/ENOOK/sm9518/reddit/outputs" # save outputs

lf = pl.scan_parquet(f"{in_dir}/*.parquet").select(["city", "author", "created_utc"])

# --- Part 1: comments and unique authors per city x month ---
monthly = (
    lf.with_columns(
        pl.from_epoch("created_utc", time_unit="s").dt.truncate("1mo").alias("month")
    )
    .group_by(["city", "month"])
    .agg(
        pl.len().alias("n_comments"),
        pl.col("author").n_unique().alias("n_authors"),
    )
    .sort(["city", "month"])
    .collect()
)
monthly.write_csv(f"{out_dir}/monthly_volume.csv")

print("Total comments:", f"{monthly['n_comments'].sum():,}")

print("\nFirst month with 1,000+ comments, by city:")
first_busy = (
    monthly.filter(pl.col("n_comments") >= 1000) # first month with over 1k comments
    .group_by("city")
    .agg(pl.col("month").min().alias("first_busy_month"))
    .sort("first_busy_month")
)
with pl.Config(tbl_rows=40):
    print(first_busy)

# --- Part 3: top 20 authors overall (look for bots) ---
top_authors = (
    lf.group_by("author")
    .agg(pl.len().alias("n_comments"))
    .sort("n_comments", descending=True)
    .head(20)
    .collect()
)
print("\nTop 20 authors:")
with pl.Config(tbl_rows=20):
    print(top_authors)


lf = pl.scan_parquet("/scratch/gpfs/ENOOK/sm9518/reddit/parquet/comments/*.parquet")
(lf.filter(pl.col("author").str.contains(r"(?i)(bot$|^automoderator$)"))
   .group_by("author").agg(pl.len().alias("n"))
   .sort("n", descending=True).head(20).collect())

# --- Part 2: posting concentration per city ---
bots = []  # fill in from the bot check, if any turn up

per_author = (
    lf.filter(~pl.col("author").is_in(bots))
    .group_by(["city", "author"])
    .agg(pl.len().alias("n"))
    .collect()
)

per_author = per_author.with_columns(
    pl.col("n").rank(method="ordinal", descending=True).over("city").alias("rank"),  # move 1
    pl.len().over("city").alias("n_authors"),                                         # move 2
)

per_author = per_author.with_columns(                                                 # move 3
    (pl.col("rank") <= (pl.col("n_authors") * 0.10).ceil()).alias("top10"),
    (pl.col("rank") <= (pl.col("n_authors") * 0.01).ceil()).alias("top1"),
)

concentration = (                                                                     # move 4
    per_author.group_by("city")
    .agg(
        pl.col("n_authors").first(),
        pl.col("n").sum().alias("n_comments"),
        (pl.col("n").filter(pl.col("top1")).sum() / pl.col("n").sum()).alias("top1_share"),
        (pl.col("n").filter(pl.col("top10")).sum() / pl.col("n").sum()).alias("top10_share"),
    )
    .sort("top1_share", descending=True)
)
concentration.write_csv(f"{out_dir}/concentration.csv")

print("\nPosting concentration by city:")
with pl.Config(tbl_rows=40):
    print(concentration)

print("# of comments below cutoff")
# --- Word-count cutoffs ---
lf = pl.scan_parquet(f"{in_dir}/*.parquet").select(["city", "text"])

lf = lf.with_columns(
    pl.col("text").str.count_matches(r"\S+").alias("n_words")  # count words once, reuse below
)

overall = lf.select(
    pl.len().alias("n_comments"),
    (pl.col("n_words") < 15).sum().alias("n_below_15"),
    (pl.col("n_words") < 25).sum().alias("n_below_25"),
    (pl.col("n_words") < 15).mean().alias("share_below_15"),
    (pl.col("n_words") < 25).mean().alias("share_below_25"),
    pl.col("n_words").median().alias("median_words"),
).collect()

print("\nComments below word cutoffs (overall):")
print(overall)

by_city = (
    lf.group_by("city")
    .agg(
        (pl.col("n_words") < 15).mean().alias("share_below_15"),
        (pl.col("n_words") < 25).mean().alias("share_below_25"),
        pl.col("n_words").median().alias("median_words"),
    )
    .sort("share_below_25", descending=True)
    .collect()
)
by_city.write_csv(f"{out_dir}/word_cutoffs_by_city.csv")

print("\nComments below word cutoffs, by city:")
with pl.Config(tbl_rows=40):
    print(by_city)