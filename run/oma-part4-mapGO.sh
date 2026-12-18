#!/bin/sh
#SBATCH --output=slurm/oma4.%J.out
#SBATCH --error=slurm/oma4.%J.error
#SBATCH --job-name=oma4
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --mem=16GB
#SBATCH --time 04:00:00

# Part 4: map OMA's GO terms to the gene set (HOWTO step 7) -> mapGO/<PREFIX>.GO.tsv and mapGO/go.tsv.
# submit_oma_runs.sh chains it after part 3 (afterok). Run it from the run folder:
#   sbatch oma-part4-mapGO.sh [PREFIX]
# PREFIX defaults to the genome code make_oma_db_files.pl wrote ("wrote DB/<PREFIX>.fa" in make_oma_db_files.log).
set -eu

# a gene set that IS a reference genome has no OMA run here (see oma-part3.sh)
if [ -e REFERENCE_GENOME.txt ]; then
  echo "ERROR: this gene set is a reference genome; map GO in the template's reference_run instead." >&2
  exit 1
fi

PREFIX=${1:-}
if [ -z "$PREFIX" ] && [ -e make_oma_db_files.log ]; then
  PREFIX=$(sed -n 's#^wrote DB/\([^ /]*\)\.fa .*#\1#p' make_oma_db_files.log | head -1)
fi
if [ -z "$PREFIX" ] || [ ! -e "DB/$PREFIX.fa" ]; then
  echo "ERROR: no genome code (give it: sbatch oma-part4-mapGO.sh <PREFIX>; got '${PREFIX}')" >&2
  exit 1
fi
for needed in Output/Map-SeqNum-ID.txt Output/gene_function.gaf; do
  [ -s "$needed" ] || { echo "ERROR: $needed missing or empty: has part 3 finished?" >&2; exit 1; }
done

echo "$(date '+%F %T') mapGO for $PREFIX in $(pwd)"
cd mapGO
./get_OMA_GO_terms.sh "$PREFIX"

# the result must have rows, or the step failed quietly
[ -s "$PREFIX.GO.tsv" ] || { echo "ERROR: mapGO/$PREFIX.GO.tsv is empty" >&2; exit 1; }
echo "$(date '+%F %T') done: mapGO/$PREFIX.GO.tsv $(wc -l < "$PREFIX.GO.tsv") rows"
