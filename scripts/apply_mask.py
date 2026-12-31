import os
import re
import polars as pl

base_dir = "/scratch/gpfs/ENOOK/sm9518/reddit"
pq_dir = f"{base_dir}/parquet"
out_dir = f"{pq_dir}/masked"
mask_path = f"{base_dir}/outputs/annotations/mask_list_v1.parquet"


def build_masker(masks, city):
    rows = masks.filter(pl.col("city") == city)
    # lowercase name -> its token, e.g. {"marta": "[ORG]", "buckhead": "[PLACE]"}
    lookup = dict(zip(rows["entity_key"], rows["mask_token"]))

    # longest names first, so "St. Petersburg" matches before "St."
    names = sorted(lookup, key=len, reverse=True)
    pattern = re.compile(
        r"(?<!\w)(?:" + "|".join(re.escape(n) for n in names) + r")(?!\w)",
        flags=re.IGNORECASE,
    )

    def mask(text):
        return pattern.sub(lambda m: lookup.get(m.group(0).lower(), m.group(0)), text)

    return mask


def main():
    os.makedirs(out_dir, exist_ok=True)
    masks = pl.read_parquet(mask_path)

    # Slurm gives each array task a number 0-31; use it to pick a city
    cities = sorted(masks["city"].unique().to_list())
    city = cities[int(os.environ["SLURM_ARRAY_TASK_ID"])]

    # ----- load this city's texts: comments + kept submissions, 15+ words -----
    cols = ["id", "city", "kind", "author", "created_utc", "text"]
    com = pl.read_parquet(f"{pq_dir}/comments/{city}.parquet", columns=cols)
    sub = (pl.read_parquet(f"{pq_dir}/submissions/{city}.parquet",
                           columns=cols + ["removed_by_category"])
             .filter(pl.col("removed_by_category").is_null())
             .drop("removed_by_category"))
    df = pl.concat([com, sub])
    df = df.filter(pl.col("text").str.count_matches(r"\S+") >= 15)
    print(city, "texts:", f"{df.height:,}", flush=True)

    # ----- apply the masks -----
    mask = build_masker(masks, city)
    df = df.with_columns(
        pl.col("text").map_elements(mask, return_dtype=pl.String).alias("masked_text")
    )

    # ----- save, keeping both the original and the masked text -----
    df.write_parquet(f"{out_dir}/{city}.parquet")

    has_mask = df["masked_text"].str.contains(r"\[(PLACE|ORG|TEAM)\]")
    print(f"{city}: saved {df.height:,} texts, {has_mask.mean():.1%} with a mask", flush=True)


if __name__ == "__main__":
    main()