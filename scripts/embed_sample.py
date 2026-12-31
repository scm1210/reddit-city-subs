import numpy as np
import polars as pl
from sentence_transformers import SentenceTransformer

base_dir = "/scratch/gpfs/ENOOK/sm9518/reddit"
model_path = "/scratch/gpfs/ENOOK/shared_models/all-mpnet-base-v2"


def main():
    sample = pl.read_parquet(f"{base_dir}/outputs/topic_sample.parquet",
                         columns=["id", "kind", "city", "masked_text"])
    texts = sample["masked_text"].to_list()
    print("Texts to embed:", f"{len(texts):,}", flush=True)

    model = SentenceTransformer(model_path, device="cuda")
    model.half() # quantize it to 16 bit

    emb = model.encode(
        texts,
        batch_size = 256,
        show_progress_bar = True,
        normalize_embeddings = True,  # scale to unit length so the dot product is the cosine similarity
        convert_to_numpy = True,
    )

    np.save(f"{base_dir}/outputs/topic_sample_emb.npy", emb.astype(np.float16))
    sample.select("id", "kind", "city").write_parquet(f"{base_dir}/outputs/topic_sample_ids.parquet")
    print("Saved embeddings:", emb.shape, flush=True)

if __name__ == "__main__":
    main()
