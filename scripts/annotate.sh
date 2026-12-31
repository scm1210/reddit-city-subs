#!/bin/bash
#SBATCH --job-name=annotate
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=4
#SBATCH --mem=96G
#SBATCH --gres=gpu:1
#SBATCH --constraint=gpu80
#SBATCH --time=01:00:00
#SBATCH --output=/scratch/gpfs/ENOOK/sm9518/reddit/logs/%x_%j.out

module purge
module load anaconda3/2026.7 cudatoolkit/13.0
conda activate /scratch/gpfs/ENOOK/sm9518/reddit/vllm-env

export HF_HUB_OFFLINE=1
export VLLM_USE_FLASHINFER_SAMPLER=0
export VLLM_LOGGING_LEVEL=WARNING
export VLLM_CACHE_ROOT=/scratch/gpfs/ENOOK/sm9518/.cache/vllm

# settings: pass these in when you submit, e.g. MODEL=Qwen3.5-9B PILOT=50 sbatch annotate.sh
MODEL=${MODEL:?set MODEL, e.g. MODEL=Qwen3.5-9B}
PROMPT=${PROMPT:-place_v1}
GPUS=${GPUS:-1}
PILOT=${PILOT:-}
THINKING=${THINKING:-0}

# build the optional flags
EXTRA=""
if [ -n "$PILOT" ]; then EXTRA="$EXTRA --pilot $PILOT"; fi
if [ "$THINKING" = "1" ]; then EXTRA="$EXTRA --thinking"; fi

echo "model=$MODEL prompt=$PROMPT gpus=$GPUS pilot=$PILOT thinking=$THINKING"

python /scratch/gpfs/ENOOK/sm9518/reddit/scripts/annotate.py \
    --model "$MODEL" --prompt "$PROMPT" --gpus "$GPUS" $EXTRA