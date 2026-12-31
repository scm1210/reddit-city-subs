#!/bin/bash
#SBATCH --job-name=apply_mask
#SBATCH --array=0-31
#SBATCH --cpus-per-task=1
#SBATCH --mem=32G
#SBATCH --time=01:30:00
#SBATCH --output=/scratch/gpfs/ENOOK/sm9518/reddit/logs/%x_%A_%a.out

module load anaconda3/2026.7
conda activate /scratch/gpfs/ENOOK/sm9518/reddit/env

python /scratch/gpfs/ENOOK/sm9518/reddit/scripts/apply_mask.py