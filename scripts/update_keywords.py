import re
import polars as pl
from bertopic import BERTopic
from sklearn.feature_extraction.text import CountVectorizer, ENGLISH_STOP_WORDS
from bertopic.vectorizers import ClassTfidfTransformer

base_dir = "/scratch/gpfs/ENOOK/sm9518/reddit"
run_dir = f"{base_dir}/outputs/topics/nn15_nc5_mcs500_ms10"
r_dir = f"{base_dir}/outputs/r_tables"


def distinct_label(words, k=3):
    # first k keywords that don't overlap with one already chosen ("dogs" vs "dog")
    chosen = []
    for w in words:
        if not any(w in c or c in w for c in chosen):
            chosen.append(w)
        if len(chosen) == k:
            break
    return ", ".join(chosen)


def main():
    # same texts, in the same order as the fit
    sample = pl.read_parquet(f"{base_dir}/outputs/topic_sample.parquet", columns=["id", "kind", "masked_text"])
    dt = pl.read_parquet(f"{run_dir}/doc_topics.parquet")
    assert (sample["id"] == dt["id"]).all() and (sample["kind"] == dt["kind"]).all()

    # remove the mask tokens so they can't appear in any keyword or phrase
    docs = [re.sub(r"\[(PLACE|ORG|TEAM)\]", " ", t) for t in sample["masked_text"]]
    topics = dt["topic"].to_list()

    topic_model = BERTopic.load(f"{run_dir}/model")

    vectorizer_model = CountVectorizer(
        stop_words=list(ENGLISH_STOP_WORDS),   # "place" no longer needs to be listed
        ngram_range=(1, 2),
        min_df=20,
    )
    topic_model.update_topics(
        docs,
        topics=topics,
        vectorizer_model=vectorizer_model,
        ctfidf_model=ClassTfidfTransformer(reduce_frequent_words=True),
        top_n_words=30,                      # keep 30 words per topic, not the default 10
    )

    info = topic_model.get_topic_info()
    info.to_csv(f"{run_dir}/topic_info_v2.csv", index=False)

    # ----- short labels from the new keywords -----
    labels = pl.DataFrame({
        "topic": info["Topic"].tolist(),
        "n_texts": info["Count"].tolist(),
        "label_kw": [distinct_label(r) for r in info["Representation"]],
    }).filter(pl.col("topic") != -1)
    labels.write_csv(f"{run_dir}/topic_labels_v2.csv")
    labels.write_csv(f"{r_dir}/topic_labels.csv")          # keep the R copy in sync

    # ----- topic-word weights for word clouds -----
    rows = []
    for t in labels["topic"].to_list():
        for rank, (word, weight) in enumerate(topic_model.get_topic(t), start=1):
            rows.append({"topic": t, "rank": rank, "word": word, "weight": float(weight)})

    words = pl.DataFrame(rows)
    words.write_parquet(f"{run_dir}/topic_words.parquet")
    words.write_parquet(f"{r_dir}/topic_words.parquet")
    print("topic_words:", f"{words.height:,}", "rows")

    with pl.Config(tbl_rows=30, fmt_str_lengths=50):
        print(labels.filter(pl.col("topic").is_in([0, 1, 3, 9, 29, 116, 148])))


if __name__ == "__main__":
    main()