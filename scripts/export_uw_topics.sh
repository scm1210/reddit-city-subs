#!/bin/bash
#SBATCH --job-name=uw_topics
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=8
#SBATCH --mem=64G
#SBATCH --time=02:00:00
#SBATCH --output=/scratch/gpfs/ENOOK/sm9518/reddit/logs/uw_topics_%j.out
#SBATCH --error=/scratch/gpfs/ENOOK/sm9518/reddit/logs/uw_topics_%j.err

module purge
module load anaconda3/2026.7
source /scratch/gpfs/ENOOK/sm9518/reddit/env/bin/activate

cd /scratch/gpfs/ENOOK/sm9518/reddit/scripts
python export_uw_topics.py
