#!/bin/bash
#SBATCH --job-name=liwc_agg
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=4
#SBATCH --mem=128G
#SBATCH --time=03:00:00
#SBATCH --output=/scratch/gpfs/ENOOK/sm9518/reddit/logs/liwc_agg_%j.out
#SBATCH --error=/scratch/gpfs/ENOOK/sm9518/reddit/logs/liwc_agg_%j.err

module purge
module load R/4.5.0

cd /scratch/gpfs/ENOOK/sm9518/reddit
Rscript R/load_liwc.R
