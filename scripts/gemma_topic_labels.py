import os
import polars as pl
from vllm import LLM, SamplingParams

BASE = "/scratch/gpfs/ENOOK/sm9518/reddit"
RUN = f"{BASE}/outputs/topics/nn15_nc5_mcs500_ms10"
MODEL = os.environ.get("MODEL", "/scratch/gpfs/ENOOK/shared_models/gemma-4-31B-it")
N_EX = 5          # example comments per topic
MAX_CHARS = 400   # truncate long comments

PROMPT = """You are naming topics from a topic model fit to comments in US city subreddits (r/Boston, r/Austin, and so on). Place names have been replaced with [PLACE], [ORG], or [TEAM].

Top keywords (most important first): {kw}

Example comments from this topic:
{ex}

Give a short, plain-English name for this topic (2 to 5 words) that a general reader would understand, like "Public transit", "Renting and landlords", or "Pets and animals". Respond with the name only."""


def get_examples():
    parts = []
    for f in sorted(os.listdir(f"{RUN}/assignments")):
        city = f.replace(".parquet", "")
        a = (pl.read_parquet(f"{RUN}/assignments/{f}", columns=["id", "kind", "topic", "sim"])
               .filter(pl.col("topic") >= 0)
               .sort("sim", descending=True)
               .group_by("topic").head(1))                     # best example per topic in this city
        txt = pl.read_parquet(f"{BASE}/parquet/masked/{city}.parquet", columns=["id", "kind", "masked_text"])
        parts.append(a.join(txt, on=["id", "kind"]).with_columns(pl.lit(city).alias("city")))
    return (pl.concat(parts)
              .sort("sim", descending=True)
              .group_by("topic").head(N_EX))                     # top 5 across cities, max 1 per city


def main():
    ex = get_examples()
    ex.write_parquet(f"{BASE}/outputs/topic_examples.parquet")  # reddit text: stays on della

    words = pl.read_parquet(f"{BASE}/outputs/r_tables/topic_words.parquet")
    labels = pl.read_csv(f"{BASE}/outputs/r_tables/topic_labels.csv")
    topics = sorted(words["topic"].unique().to_list())

    msgs = []
    for t in topics:
        kw = ", ".join(words.filter(pl.col("topic") == t).sort("rank").head(15)["word"].to_list())
        docs = ex.filter(pl.col("topic") == t)["masked_text"].to_list()
        docs = "\n".join(f"- {' '.join(d.split())[:MAX_CHARS]}" for d in docs)
        msgs.append([{"role": "user", "content": PROMPT.format(kw=kw, ex=docs)}])

    llm = LLM(model=MODEL, max_model_len=4096)
    outs = llm.chat(msgs, SamplingParams(temperature=0, max_tokens=20))
    names = [o.outputs[0].text.strip().split("\n")[0].strip(' "\'.') for o in outs]

    res = (pl.DataFrame({"topic": topics, "label_gemma": names})
             .join(labels, on="topic", how="left"))
    res.write_csv(f"{BASE}/outputs/r_tables/topic_labels_gemma.csv")
    print(res.head(40))


if __name__ == "__main__":
    main()
