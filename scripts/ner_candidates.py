import os
import sys
from collections import Counter, defaultdict
import polars as pl
import spacy
from tqdm import tqdm

out_dir = "/scratch/gpfs/ENOOK/sm9518/reddit/outputs"
part_dir = f"{out_dir}/ner_parts"
os.makedirs(part_dir, exist_ok=True)
keep_labels = {"GPE", "LOC", "FAC", "ORG"}

sample = pl.read_parquet(f"{out_dir}/ner_sample.parquet", columns=["city", "text"])

# Slurm gives each array task a number 0-31; use it to pick a city
cities = sorted(sample["city"].unique().to_list())
city = cities[int(os.environ["SLURM_ARRAY_TASK_ID"])]
texts_city = sample.filter(pl.col("city") == city)["text"]
print("City:", city, "docs:", len(texts_city), flush=True)

nlp = spacy.load("en_core_web_sm", disable=["parser", "lemmatizer", "tagger", "attribute_ruler"])

counts = Counter()
examples = defaultdict(list)

docs = nlp.pipe((t[:2000] for t in texts_city), batch_size=1000)
for doc in tqdm(docs, total=len(texts_city), mininterval=60):
    seen = set()
    for ent in doc.ents:
        if ent.label_ in keep_labels:
            key = (ent.label_, ent.text.strip())
            if key not in seen:
                seen.add(key)
                counts[key] += 1
                if len(examples[key]) < 3:
                    start = max(ent.start_char - 100, 0)
                    examples[key].append(doc.text[start:ent.end_char + 100].replace("\n", " "))

part = pl.DataFrame(
    [(city, l, t, n, " ||| ".join(examples[(l, t)])) for (l, t), n in counts.items()],
    schema=["city", "label", "entity", "n_docs", "examples"],
    orient="row",
)
part.write_parquet(f"{part_dir}/{city}.parquet")
print("Saved", part.height, "entities", flush=True)