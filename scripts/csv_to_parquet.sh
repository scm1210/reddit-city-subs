#!/bin/bash
#SBATCH --job-name=csv2parquet
#SBATCH --cpus-per-task=4
#SBATCH --mem=48G
#SBATCH --time=02:00:00
#SBATCH --output=/scratch/gpfs/ENOOK/sm9518/reddit/logs/%x_%j.out

module load anaconda3/2026.7
conda activate /scratch/gpfs/ENOOK/sm9518/reddit/env

python /scratch/gpfs/ENOOK/sm9518/reddit/scripts/csv_to_parquet.py