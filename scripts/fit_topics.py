import argparse
import numpy as np
import polars as pl
import os
from cuml.manifold import UMAP
from cuml.cluster import HDBSCAN
from sklearn.feature_extraction.text import CountVectorizer, ENGLISH_STOP_WORDS
from bertopic.vectorizers import ClassTfidfTransformer
from bertopic import BERTopic

base_dir = "/scratch/gpfs/ENOOK/sm9518/reddit"
out_dir = f"{base_dir}/outputs"


def main():
    # ----- settings from the command line -----
    parser = argparse.ArgumentParser(description="Set hyperparameters for the topic model")
    parser.add_argument("--n_neighbors", type=int, default=15,
                        help="how much local structure each point looks at")
    parser.add_argument("--n_components", type=int, default=5,
                        help="what to reduce the 768-dim embeddings to")
    parser.add_argument("--min_distance", type=float, default=0.0,
                        help="how tightly similar texts can pack together")
    parser.add_argument("--cluster_size", type=int, default=500,
                        help="smallest cluster that counts as a topic")
    parser.add_argument("--min_samples", type=int, default=10,
                        help="how strict 'dense enough' is; lower = fewer outliers")
    parser.add_argument("--min_df", type=int, default=20,
                        help="ignore keyword terms that appear in fewer than this many texts")
    args = parser.parse_args()

    # name each run by its settings, so refits never overwrite each other
    # e.g. "nn15_nc5_mcs500_ms10"
    run_name = f"nn{args.n_neighbors}_nc{args.n_components}_mcs{args.cluster_size}_ms{args.min_samples}"
    print("Run:", run_name, flush=True)

    # ----- step 1: load the embeddings and the texts they belong to -----
    emb = np.load(f"{out_dir}/topic_sample_emb.npy").astype(np.float32)
    ids = pl.read_parquet(f"{out_dir}/topic_sample_ids.parquet")
    sample = pl.read_parquet(f"{out_dir}/topic_sample.parquet",
                             columns=["id", "kind", "city", "year", "masked_text"])

    # the embeddings were made from topic_sample.parquet in its own row order,
    # so row i of emb belongs to row i of sample; check that before going further
    assert emb.shape[0] == sample.height == ids.height
    assert (ids["id"] == sample["id"]).all() and (ids["kind"] == sample["kind"]).all()

    docs = sample["masked_text"].to_list()
    print("Loaded", f"{len(docs):,}", "texts and embeddings of shape", emb.shape, flush=True)

    # ----- step 2: components -----
    umap_model = UMAP(
        n_neighbors=args.n_neighbors,     # how much local structure each point looks at
        n_components=args.n_components,   # reduce 768 dimensions for clustering
        min_dist=args.min_distance,       # let similar texts pack tightly (good for clustering)
        random_state=42,
    )

    hdbscan_model = HDBSCAN(
        min_cluster_size=args.cluster_size,   # smallest group that counts as a topic
        min_samples=args.min_samples,         # lower = fewer outliers
        prediction_data=True,
    )

    # the mask tokens would otherwise show up as keywords ("place", "org", "team")
    stop_words = list(ENGLISH_STOP_WORDS) + ["org", "team"]
    vectorizer_model = CountVectorizer(
        stop_words=stop_words,
        ngram_range=(1, 2),       # single words and two-word phrases
        min_df=args.min_df,       # ignore rare terms
    )

    ctfidf_model = ClassTfidfTransformer(reduce_frequent_words=True)

    topic_model = BERTopic(
        umap_model=umap_model,
        hdbscan_model=hdbscan_model,
        vectorizer_model=vectorizer_model,
        ctfidf_model=ctfidf_model,
        calculate_probabilities=False,   # one topic per text is enough; probabilities are slow at 2M
        verbose=True,
    )

    topics, _ = topic_model.fit_transform(docs, embeddings=emb)

    info = topic_model.get_topic_info()
    n_topics = (info["Topic"] != -1).sum()
    outlier_share = (np.array(topics) == -1).mean()
    print(f"Topics: {n_topics}   outlier share: {outlier_share:.1%}", flush=True)

    # save the topic model

    run_dir = f"{out_dir}/topics/{run_name}"
    os.makedirs(run_dir, exist_ok=True)

    # each texts topic matched by id/kind/city
    sample.select("id", "kind", "city", "year").with_columns(
        pl.Series("topic", topics)
    ).write_parquet(f"{run_dir}/doc_topics.parquet") # write the topics to the parquet
    
    info.to_csv(f"{run_dir}/topic_info.csv", index=False)

    # topic centroids or the average embedding of the topic texts 
    # we will use this later to assign the texts to topics 
    topic_arr = np.array(topics)
    topic_ids = sorted(t for t in set(topics) if t != -1)
    centroids = np.stack([emb[topic_arr == t].mean(axis=0) for t in topic_ids]) # stack the matricies 
    centroids /= np.linalg.norm(centroids, axis=1,keepdims=True) # transform back to unity length
    np.save(f"{run_dir}/centroids.npy", centroids.astype(np.float32))
    np.save(f"{run_dir}/centroid_topic_ids.npy", np.array(topic_ids))

    # the model itself, so you can reload it to explore or relabel topics
    topic_model.save(f"{run_dir}/model", serialization="safetensors", save_ctfidf=True,
                     save_embedding_model="/scratch/gpfs/ENOOK/shared_models/all-mpnet-base-v2")

    print("Saved to", run_dir, flush=True)



if __name__ == "__main__":
    main()