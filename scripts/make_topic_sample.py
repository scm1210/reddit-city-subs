import os 
import polars as pl

base_dir = "/scratch/gpfs/ENOOK/sm9518/reddit"
masked_dir = f"{base_dir}/parquet/masked"
out_path = f"{base_dir}/outputs/topic_sample.parquet"

cap_per_author = 50
per_year = 5700
start_year = 2013

def main():
    cities = sorted(f.replace(".parquet","") for f in os.listdir(masked_dir))
    samples = []

    for city in cities:
        df = pl.read_parquet(f"{masked_dir}/{city}.parquet",
                             columns=["id", "city", "kind", "author", "created_utc", "masked_text"])
        df = df.with_columns(pl.from_epoch("created_utc", time_unit="s").dt.year().alias("year"))
        df = df.filter(pl.col("year") >= start_year)

        # shuffle first, so "first N" below means "a random N"
        df = df.sample(fraction=1.0, shuffle=True, seed=42)

        # cap each author, then cap each year
        df = df.filter(pl.int_range(pl.len()).over("author") < cap_per_author)
        df = df.filter(pl.int_range(pl.len()).over("year") < per_year)

        samples.append(df)
        print(f"{city:15} sampled={df.height:,}  authors={df['author'].n_unique():,}", flush=True)

    sample = pl.concat(samples)
    sample.write_parquet(out_path)
    print("Total:", f"{sample.height:,}", "→", out_path)

if __name__ == "__main__":
    main()
