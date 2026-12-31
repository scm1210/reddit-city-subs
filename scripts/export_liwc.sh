#!/bin/bash
#SBATCH --job-name=liwc_export
#SBATCH --array=0-31
#SBATCH --cpus-per-task=2
#SBATCH --mem=48G
#SBATCH --time=02:00:00
#SBATCH --output=/scratch/gpfs/ENOOK/sm9518/reddit/logs/%x_%A_%a.out

module load anaconda3/2026.7
conda activate /scratch/gpfs/ENOOK/sm9518/reddit/env

python /scratch/gpfs/ENOOK/sm9518/reddit/scripts/export_liwc.py