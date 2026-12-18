#!/usr/bin/bash
# Submits OMA runs set up by setup_oma_runs.sh: part 1, then part 2 (afterok part 1), then part 3
# (afterok part 2), then part 4 = GO mapping (afterok part 3; mapGO/<PREFIX>.GO.tsv), per run.
# Takes the same list file (or paths on the command line). A run set up before part 4 existed gets
# oma-part4-mapGO.sh copied in here. Part 4's job name: OMA_MAPGO_JOB_NAME in oma.conf (default oma4).
#
#   bash submit_oma_runs.sh [-c oma.conf] -f LIST
#   bash submit_oma_runs.sh [-c oma.conf] <organism>/<genome>/<geneset> [...]
#
# A run is skipped when it is not set up (no DB/*.fa beside parameters.drw), when parameters.drw still
# has no species tree, or when it was submitted before (slurm/submitted.txt, written here, or any
# slurm/oma1-* log). Output also goes to $OMA_TEMPLATES/submit_oma_runs.<date>.log. Paths: -c FILE or ./oma.conf.
set -uo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# settings: -c/--conf FILE, else ./oma.conf (lib/conf.sh)
source "$HERE/lib/conf.sh"; find_conf oma.conf "$@"; set -- "${ARGS[@]}"; OMA_CONF=$CONF
# shellcheck disable=SC1090
source "$OMA_CONF"
OMA_TEMPLATES=${OMA_TEMPLATES:-$OMA_V2/OMA_TEMPLATE_RUNS}
LOG=$OMA_TEMPLATES/submit_oma_runs.$(date +%Y-%m-%d).log

RUNS=()
if [ "${1:-}" = -f ]; then
  [ -r "${2:-}" ] || { echo "ERROR: list file '${2:-}' missing"; exit 1; }
  while IFS= read -r line; do
    line=${line%%#*}
    read -r geneset _ <<< "$line"
    [ -n "${geneset:-}" ] && RUNS+=("${geneset%/}")
  done < "$2"
elif [ -n "${1:-}" ] && [ "${1:0:1}" != - ]; then
  for arg in "$@"; do RUNS+=("${arg%/}"); done
else
  sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 1
fi
[ ${#RUNS[@]} -gt 0 ] || { echo "ERROR: no runs given"; exit 1; }

{
  for geneset in "${RUNS[@]}"; do
    run=$OMA_V2/$geneset
    if [ ! -e "$run/parameters.drw" ] || ! ls "$run"/DB/*.fa > /dev/null 2>&1; then
      echo "$geneset: SKIPPED, not set up (run setup_oma_runs.sh first)"; continue
    fi
    if ! grep -q "^SpeciesTree := '(" "$run/parameters.drw"; then
      echo "$geneset: SKIPPED, no species tree in parameters.drw (make_oma_db_files.pl not run?)"; continue
    fi
    if [ -e "$run/slurm/submitted.txt" ] || ls "$run"/slurm/oma1-* > /dev/null 2>&1; then
      echo "$geneset: SKIPPED, submitted before (see $run/slurm/)"; continue
    fi
    part2=$(cd "$run" && ls oma-part2*.sh 2>/dev/null | head -1)
    [ -n "$part2" ] || { echo "$geneset: SKIPPED, no oma-part2*.sh"; continue; }

    # part 4 (GO mapping): runs set up before it existed get it from the repo
    [ -e "$run/oma-part4-mapGO.sh" ] || cp -p "$HERE/run/oma-part4-mapGO.sh" "$run/" \
      || { echo "$geneset: SKIPPED, could not copy oma-part4-mapGO.sh"; continue; }

    cd "$run" || continue
    j1=$(sbatch --parsable oma-part1.sh) \
      && j2=$(sbatch --parsable --dependency=afterok:"$j1" "$part2") \
      && j3=$(sbatch --parsable --dependency=afterok:"$j2" oma-part3.sh) \
      && j4=$(sbatch --parsable --dependency=afterok:"$j3" --job-name="${OMA_MAPGO_JOB_NAME:-oma4}" oma-part4-mapGO.sh) \
      || { echo "$geneset: SUBMIT FAILED (part1=${j1:-} part2=${j2:-} part3=${j3:-}); check squeue before retrying"; continue; }
    echo "$(date '+%F %T') part1 $j1 part2 $j2 part3 $j3 part4(mapGO) $j4" >> slurm/submitted.txt
    echo "$geneset: part1 $j1  part2 $j2  part3 $j3  part4(mapGO) $j4"
  done
} 2>&1 | tee -a "$LOG"
