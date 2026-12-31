#!/bin/bash
#SBATCH --job-name=topic_liwc
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=4
#SBATCH --mem=160G
#SBATCH --time=03:00:00
#SBATCH --output=/scratch/gpfs/ENOOK/sm9518/reddit/logs/topic_liwc_%j.out
#SBATCH --error=/scratch/gpfs/ENOOK/sm9518/reddit/logs/topic_liwc_%j.err

module purge
module load R/4.5.0

cd /scratch/gpfs/ENOOK/sm9518/reddit
Rscript R/topic_liwc.R
