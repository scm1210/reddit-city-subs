import glob
import os
import polars as pl

ann_dir = "/scratch/gpfs/ENOOK/sm9518/reddit/outputs/annotations"
gold = pl.read_csv(f"{ann_dir}/gold_pilot50.csv")

rows = []
for f in sorted(glob.glob(f"{ann_dir}/*__pilot50.parquet")):
    m = pl.read_parquet(f).join(gold, on="cand_id")
    rows.append({
        "run": os.path.basename(f).replace("__pilot50.parquet", ""),
        "n": m.height,
        "acc_5cat": round((m["llm_label"] == m["gold"]).mean(), 2),
        "acc_mask": round(((m["llm_label"] != "not_place") == (m["gold"] != "not_place")).mean(), 2),
    })

with pl.Config(tbl_rows=50, fmt_str_lengths=60):
    print(pl.DataFrame(rows).sort("acc_mask", descending=True))