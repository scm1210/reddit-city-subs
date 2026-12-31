#!/bin/bash
#SBATCH --job-name=assign
#SBATCH --array=0-31
#SBATCH --cpus-per-task=4
#SBATCH --mem=64G
#SBATCH --gres=gpu:1
#SBATCH --time=02:00:00
#SBATCH --output=/scratch/gpfs/ENOOK/sm9518/reddit/logs/%x_%A_%a.out

module purge
module load anaconda3/2026.7 cudatoolkit/13.0
conda activate /scratch/gpfs/ENOOK/sm9518/reddit/vllm-env
export HF_HUB_OFFLINE=1

python /scratch/gpfs/ENOOK/sm9518/reddit/scripts/assign_topics.py