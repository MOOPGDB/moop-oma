#!/bin/bash
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --mem=16GB
#SBATCH --job-name=oma1
#SBATCH --output=slurm/oma1-%J.log
#SBATCH --export=None
#SBATCH --error=slurm/oma1-%J.err

#module load oma/2.6.0
OMA=@OMA_BIN@/oma

# a gene set that IS a reference genome has no OMA run of its own (make_oma_db_files.pl wrote
# REFERENCE_GENOME.txt): its orthologs come from the template's shared reference run
if [ -e REFERENCE_GENOME.txt ]; then
  echo "ERROR: this gene set is the reference genome $(sed -n 's/^reference: //p' REFERENCE_GENOME.txt): nothing is run in this directory." >&2
  echo "       Its orthologs come from the shared reference run, OMA_TEMPLATE_RUNS/<template>/reference_run;" >&2
  echo "       oma_status_check.sh shows that run's next step (REFRUN)." >&2
  exit 1
fi

# the species tree is filled in per target by OMA_TEMPLATE_RUNS/make_oma_db_files.pl
if grep -q "^SpeciesTree := 'SET_BY_make_oma_db_files.pl';" parameters.drw; then
  echo "ERROR: parameters.drw still has the placeholder SpeciesTree; run make_oma_db_files.pl PREFIX first" >&2
  exit 1
fi

$OMA -c
