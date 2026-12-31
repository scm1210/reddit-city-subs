#!/bin/bash
#SBATCH --job-name=fit_topics
#SBATCH --cpus-per-task=8
#SBATCH --mem=128G
#SBATCH --gres=gpu:1
#SBATCH --constraint=gpu80
#SBATCH --time=03:00:00
#SBATCH --output=/scratch/gpfs/ENOOK/sm9518/reddit/logs/%x_%j.out

module purge
module load anaconda3/2026.7
conda activate /scratch/gpfs/ENOOK/sm9518/reddit/topic-env
export HF_HUB_OFFLINE=1

python /scratch/gpfs/ENOOK/sm9518/reddit/scripts/fit_topics.py "$@"