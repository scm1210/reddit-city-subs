# =====================================================================
# annotate.py
# Label NER place candidates with an LLM (vLLM), one model per run.
#
# Example usage:
#   python annotate.py --model Llama-3.1-8B-Instruct --pilot 50
#   python annotate.py --model Qwen3.5-9B --pilot 50 --thinking
#   python annotate.py --model Llama-3.3-70B-Instruct --gpus 2
# =====================================================================

# ---------------- light imports (fast to load) ----------------
import argparse
import os
import math
import re
import polars as pl

# ---------------- constants ----------------
base_dir = "/scratch/gpfs/ENOOK/sm9518/reddit"       # project folder
model_dir = "/scratch/gpfs/ENOOK/shared_models"      # lab's shared models

# the five categories; also used to constrain what the model can output
labels = ["local_place",
          "regional_place",
          "sports_team",
          "local_org",
          "not_place"]


# ---------------- helper functions ----------------
def format_examples(examples):
    # turn "snippet 1 ||| snippet 2 ||| snippet 3" into a numbered list
    if examples is None:
        return "(none)"
    snippets = examples.split(" ||| ")
    return "\n".join(f"{i + 1}. {s.strip()}" for i, s in enumerate(snippets))


def find_label(text):
    # thinking mode: drop the reasoning, then take the last label mentioned
    if "</think>" in text:
        text = text.split("</think>")[-1]
    found = re.findall("|".join(labels), text)
    return found[-1] if found else "unparsed"


# ---------------- main script ----------------
# everything runs inside main() so that vLLM's worker processes, which
# re-read this file when they start, don't re-run the whole script
def main():

    # ----- settings from the command line -----
    parser = argparse.ArgumentParser(description="Label NER candidates with models")
    parser.add_argument("--model", required=True,
                        help="folder name in shared models, e.g. Qwen3.5-27B")
    parser.add_argument("--prompt", default="place_v1",
                        help="prompt file name in prompts/ without .txt extension")
    parser.add_argument("--input", default="outputs/ner_candidates.csv")
    parser.add_argument("--outdir", default="outputs/annotations")
    parser.add_argument("--pilot", type=int, default=None,
                        help="run a random sample of N candidates for testing")
    parser.add_argument("--gpus", type=int, default=1,
                        help="number of GPUs to split the model across (2 for 70B)")
    parser.add_argument("--thinking", action="store_true",
                        help="let reasoning models think first (for the tie-breaker run)")
    args = parser.parse_args()

    # ----- decide the output file up front; stop now if it already exists -----
    out_dir = os.path.join(base_dir, args.outdir)
    os.makedirs(out_dir, exist_ok=True)

    name = f"{args.model}__{args.prompt}"          # e.g. Qwen3.5-9B__place_v1
    if args.thinking:
        name += "__thinking"
    if args.pilot is not None:
        name += f"__pilot{args.pilot}"
    out_path = os.path.join(out_dir, f"{name}.parquet")

    if os.path.exists(out_path):
        raise SystemExit(f"Refusing to overwrite {out_path}. Please rename or change --prompt")

    # ----- load candidates -----
    cands = pl.read_csv(os.path.join(base_dir, args.input))
    print("Candidates loaded:", f"{cands.height:,}")

    # combine case variants (e.g. "Austin" and "austin") within each city
    cands = cands.with_columns(pl.col("entity").str.to_lowercase().alias("entity_key"))

    cands = (
        cands.sort("n_docs", descending=True)
        .group_by(["city", "entity_key"])
        .agg(
            pl.col("entity").first(),       # spelling of the most common variant
            pl.col("label").first(),        # label spaCy assigned it
            pl.col("examples").first(),     # snippets of the most common variant
            pl.col("n_docs").sum(),         # mentions from all variants
        )
    )

    # recompute city_share now that variants are combined
    cands = cands.with_columns(pl.col("n_docs").sum().over("entity_key").alias("total_docs"))
    cands = cands.with_columns((pl.col("n_docs") / pl.col("total_docs")).alias("city_share"))

    # sort so the order is fully determined (entity_key breaks ties),
    # then number the rows; cand_id is the same in every run, for every model
    cands = cands.sort(["city", "n_docs", "entity_key"],
                       descending=[False, True, False]).with_row_index("cand_id")
    print("After combining case variants:", f"{cands.height:,}")

    # pilot mode: a random spread across cities (same seed = same sample for every model)
    if args.pilot is not None:
        cands = cands.sample(n=args.pilot, seed=42)
        print("Running pilot over", cands.height, "candidates")

    # ----- build prompts -----
    prompt_path = os.path.join(base_dir, "prompts", f"{args.prompt}.txt")
    with open(prompt_path) as f:
        template = f.read()

    conversations = []
    for row in cands.iter_rows(named=True):
        # fill the four {placeholders} in the template
        prompt = template.format(
            city=row["city"],
            entity=row["entity"],
            city_share=f"{row['city_share']:.2f}",          # 2 decimals is enough
            examples=format_examples(row["examples"]),
        )
        # one conversation = a list with a single user message
        conversations.append([{"role": "user", "content": prompt}])

    print("Built", len(conversations), "prompts. Example:\n")
    print(conversations[0][0]["content"])
    #            [0]               → the first conversation (first candidate)
    #               [0]            → the first message in it (the user message)
    #                  ["content"] → the prompt text itself

    # ----- load the model (slow import kept here so earlier errors fail fast) -----
    from vllm import LLM, SamplingParams
    from vllm.sampling_params import StructuredOutputsParams

    model_path = os.path.join(model_dir, args.model)
    print("Loading", model_path)

    llm = LLM(
        model=model_path,
        tensor_parallel_size=args.gpus,    # split across GPUs for a larger model
        max_model_len=4096,                # our prompts are short; frees memory
        seed=42,
    )

    # ----- set up how the model generates -----
    if args.thinking:
        # free text: the model reasons first, and we find the label in its answer later
        params = SamplingParams(temperature=0, max_tokens=2048)
    else:
        # output can only be one of the five labels
        params = SamplingParams(
            temperature=0,
            max_tokens=10,
            logprobs=1,                    # record the probability of each token it picks
            structured_outputs=StructuredOutputsParams(choice=labels),
        )

    # ----- check what the model actually sees after its chat template is applied -----
    tok = llm.get_tokenizer()
    rendered = tok.apply_chat_template(conversations[0], tokenize=False,
                                       add_generation_prompt=True,
                                       enable_thinking=args.thinking)
    print("--- end of rendered prompt ---")
    print(rendered[-300:])

    # ----- run all candidates in one batch -----
    outputs = llm.chat(
        conversations,
        params,
        chat_template_kwargs={"enable_thinking": args.thinking},   # Llama ignores this
    )
    print("Finished", len(outputs), "candidates")

    # ----- turn outputs into labels -----
    # outputs come back in the same order as conversations, which follow cands
    results = []
    for row, out in zip(cands.iter_rows(named=True), outputs):
        gen = out.outputs[0]               # we asked for one answer per prompt
        text = gen.text.strip()

        if args.thinking:
            label = find_label(text)
            prob = None                    # not meaningful after reasoning
        else:
            label = text                   # constrained, so already a clean label
            # cumulative_logprob = summed log-probabilities of the label's tokens
            prob = math.exp(gen.cumulative_logprob) if gen.cumulative_logprob is not None else None

        results.append({
            "cand_id": row["cand_id"],     # join key for merging models later
            "city": row["city"],
            "entity": row["entity"],
            "llm_label": label,
            "prob": prob,
            "raw_text": text if args.thinking else None,   # keep reasoning for review
        })

    # record the run settings in every row
    res = pl.DataFrame(results).with_columns(
        pl.lit(args.model).alias("model"),
        pl.lit(args.prompt).alias("prompt"),
        pl.lit(args.thinking).alias("thinking"),
    )

    # ----- save (out_path was set at the top) -----
    res.write_parquet(out_path)
    print("Saved", out_path)

    # ----- quick summary -----
    print(res["llm_label"].value_counts().sort("count", descending=True))
    if not args.thinking:
        print("Median label probability:", round(res["prob"].median(), 3))


# only run main() when this file is executed directly (not when a worker re-reads it)
if __name__ == "__main__":
    main()