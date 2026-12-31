import os
import numpy as np
import polars as pl
import torch
from sentence_transformers import SentenceTransformer

base_dir = "/scratch/gpfs/ENOOK/sm9518/reddit"
masked_dir = f"{base_dir}/parquet/masked"
run_dir = f"{base_dir}/outputs/topics/nn15_nc5_mcs500_ms10"
out_dir = f"{run_dir}/assignments"
model_path = "/scratch/gpfs/ENOOK/shared_models/all-mpnet-base-v2"
chunk_size = 200_000          # texts per chunk, to keep memory steady


def main():
    os.makedirs(out_dir, exist_ok=True)

    cities = sorted(f.replace(".parquet", "") for f in os.listdir(masked_dir))
    city = cities[int(os.environ["SLURM_ARRAY_TASK_ID"])]

    df = pl.read_parquet(f"{masked_dir}/{city}.parquet",
                         columns=["id", "kind", "city", "author", "created_utc", "masked_text"])
    print(city, "texts:", f"{df.height:,}", flush=True)

    # centroids on the GPU, as 16-bit to match the model's output
    centroids = torch.from_numpy(np.load(f"{run_dir}/centroids.npy")).cuda().half()
    topic_ids = np.load(f"{run_dir}/centroid_topic_ids.npy")

    model = SentenceTransformer(model_path, device="cuda")
    model.half()

    best_topic, best_sim = [], []
    texts = df["masked_text"].to_list()
    for start in range(0, len(texts), chunk_size):
        chunk = texts[start:start + chunk_size]
        emb = model.encode(chunk, batch_size=256, normalize_embeddings=True,
                           convert_to_tensor=True)          # stays on the GPU

        sims = emb @ centroids.T                           # cosine similarity to every topic
        sim, idx = sims.max(dim=1)                          # best topic per text

        best_topic.append(topic_ids[idx.cpu().numpy()])
        best_sim.append(sim.float().cpu().numpy())
        print(f"  {min(start + chunk_size, len(texts)):,} / {len(texts):,}", flush=True)

    out = df.drop("masked_text").with_columns(
        pl.Series("topic", np.concatenate(best_topic)),
        pl.Series("sim", np.concatenate(best_sim)),
    )
    out.write_parquet(f"{out_dir}/{city}.parquet")
    print(f"{city}: saved {out.height:,}, median similarity {out['sim'].median():.3f}", flush=True)


if __name__ == "__main__":
    main()