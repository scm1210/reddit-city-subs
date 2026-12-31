#!/bin/bash
#SBATCH --job-name=gemma_labels
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=8
#SBATCH --mem=64G
#SBATCH --gres=gpu:1
#SBATCH --constraint=gpu80
#SBATCH --time=02:00:00
#SBATCH --output=/scratch/gpfs/ENOOK/sm9518/reddit/logs/gemma_labels_%j.out
#SBATCH --error=/scratch/gpfs/ENOOK/sm9518/reddit/logs/gemma_labels_%j.err

module purge
module load anaconda3/2026.7 cudatoolkit/13.0
conda activate /scratch/gpfs/ENOOK/sm9518/reddit/vllm-env

export HF_HUB_OFFLINE=1
export VLLM_USE_FLASHINFER_SAMPLER=0
export VLLM_LOGGING_LEVEL=WARNING
export VLLM_CACHE_ROOT=/scratch/gpfs/ENOOK/sm9518/.cache/vllm
export HF_HOME=/scratch/gpfs/ENOOK/sm9518/.cache/huggingface

cd /scratch/gpfs/ENOOK/sm9518/reddit/scripts
python gemma_topic_labels.py
