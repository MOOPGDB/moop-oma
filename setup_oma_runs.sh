#!/usr/bin/bash
# Sets up new OMA runs (HOWTO_NEW_SPECIES.md steps 1-3) and prints the commands that submit them.
# For each gene set: make the run dir (mirrors the datastore path), copy the template in, make slurm/,
# run make_oma_db_files.pl (DB/<PREFIX>.fa, .splice, species tree), then check its summary.
# Nothing is submitted.
#
#   bash setup_oma_runs.sh [-c oma.conf] <organism>/<genome>/<geneset> [PREFIX [LINEAGE]]
#   bash setup_oma_runs.sh [-c oma.conf] -f LIST          LIST: one gene set per line, "<organism>/<genome>/<geneset> [PREFIX [LINEAGE]]"
#                                           (blank lines and # comments skipped)
#
# PREFIX   OMA genome code; default: first 3 letters of the genus + first 3 of the species, upper case
#          (Petromyzon_marinus -> PETMAR). Several gene sets of one species share it (separate run dirs).
# LINEAGE  a species_trees.tsv lineage, only to override the NCBI taxonomy lookup.
#
# A run dir that already has parameters.drw is left alone. Output also goes to
# $OMA_TEMPLATES/setup_oma_runs.<date>.log. Paths: -c FILE or ./oma.conf (see oma.conf.example).
set -uo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# settings: -c/--conf FILE, else ./oma.conf (lib/conf.sh)
source "$HERE/lib/conf.sh"; find_conf oma.conf "$@"; set -- "${ARGS[@]}"; OMA_CONF=$CONF
# shellcheck disable=SC1090
source "$OMA_CONF"
OMA_TEMPLATES=${OMA_TEMPLATES:-$OMA_V2/OMA_TEMPLATE_RUNS}
TEMPLATE=$OMA_TEMPLATES/$DEFAULT_TEMPLATE/OMA.2.7.0
[ -d "$TEMPLATE/DB" ] || { echo "ERROR: no template $TEMPLATE" >&2; exit 1; }
# the template's reference genomes: every DB/<CODE>.fa in it
REFERENCE_CODES=" $(ls "$TEMPLATE"/DB/*.fa | xargs -n1 basename | sed 's/\.fa$//' | tr '\n' ' ')"
LOG=$OMA_TEMPLATES/setup_oma_runs.$(date +%Y-%m-%d).log

usage() { sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }

ENTRIES=()
if [ "${1:-}" = -f ]; then
  [ -r "${2:-}" ] || { echo "ERROR: list file '${2:-}' missing"; exit 1; }
  while IFS= read -r line; do
    line=${line%%#*}
    [[ $line =~ [^[:space:]] ]] && ENTRIES+=("$line")
  done < "$2"
  [ ${#ENTRIES[@]} -gt 0 ] || { echo "ERROR: no gene sets in '$2'"; exit 1; }
elif [ -n "${1:-}" ] && [ "${1:0:1}" != - ]; then
  ENTRIES+=("$*")
else
  usage
fi

[ -x "${OMA_BIN:-}/oma" ] || { echo "ERROR: OMA_BIN in $OMA_CONF has no 'oma' program ('${OMA_BIN:-}')" >&2; exit 1; }

## Copy run/ (part 1-3 scripts, parameters.drw, mapGO/) into a run dir, filling in the OMA
## program (@OMA_BIN@).
install_run_files() {
  local run=$1 f rel
  while IFS= read -r f; do
    rel=${f#"$HERE"/run/}
    mkdir -p "$run/$(dirname "$rel")" || return 1
    sed -e "s#@OMA_BIN@#$OMA_BIN#g" "$f" > "$run/$rel" || return 1
    chmod --reference="$f" "$run/$rel" || return 1
  done < <(find "$HERE/run" -type f)
}

SUBMIT=()
setup_one() {
  local geneset=$1 prefix=${2:-} lineage=${3:-}
  geneset=${geneset%/}
  local run=$OMA_V2/$geneset src=$GENOMES/$geneset
  local organism=${geneset%%/*}

  if [ "$(tr -cd / <<< "$geneset" | wc -c)" -ne 2 ]; then
    echo "$geneset: SKIPPED, must be <organism>/<genome>/<geneset>"; return
  fi
  if [ -z "$prefix" ]; then
    local genus=${organism%%_*} species=${organism#*_}
    prefix=$(tr '[:lower:]' '[:upper:]' <<< "${genus:0:3}${species:0:3}")
  fi
  if ! [[ $prefix =~ ^[A-Z0-9]{3,6}$ ]]; then
    echo "$geneset: SKIPPED, prefix '$prefix' is not 3-6 upper-case letters/digits"; return
  fi
  if [[ $REFERENCE_CODES == *" $prefix "* ]]; then
    echo "$geneset: SKIPPED, $prefix is a reference genome of the template"; return
  fi
  local f
  for f in protein.aa.fa protein2gene.txt metadata.yaml; do
    [ -s "$src/$f" ] || { echo "$geneset: SKIPPED, $src/$f missing or empty"; return; }
  done
  if [ -e "$run/parameters.drw" ]; then
    echo "$geneset: already set up, left alone"; return
  fi
  if [ -e "$OMA_V2/archived/$geneset" ] || [ -s "${OMA_ARCHIVE:-/nonexistent}/$geneset/README.md" ]; then
    echo "$geneset: already run (archived: $OMA_V2/archived/$geneset, copy: ${OMA_ARCHIVE:-?}/$geneset), left alone"; return
  fi

  echo "$(date '+%H:%M') $geneset ($prefix): copying the template"
  mkdir -p "$run" && cp -r "$TEMPLATE"/* "$run/" && mkdir -p "$run/slurm" \
    || { echo "  COPY FAILED"; return; }
  ## the run scripts, parameters.drw and mapGO come from this repo (run/), not the template:
  ## the template holds the OMA download + reference genomes; our edits are versioned here
  install_run_files "$run" || { echo "  COPY OF run/ FILES FAILED"; return; }

  ( cd "$run" && perl "$HERE/make_oma_db_files.pl" --conf "$OMA_CONF" "$prefix" $lineage > make_oma_db_files.log 2>&1 )
  local rc=$?
  sed 's/^/  /' "$run/make_oma_db_files.log"
  if [ $rc -ne 0 ]; then
    echo "  make_oma_db_files.pl FAILED (exit $rc); the run dir is left for a look: $run"; return
  fi

  ## the HOWTO's check: proteins written = proteins in the gene set minus the ones removed
  local n_in n_out
  n_in=$(grep -c '^>' "$src/protein.aa.fa")
  n_out=$(grep -c '^>' "$run/DB/$prefix.fa")
  echo "  proteins: $n_in in protein.aa.fa, $n_out in DB/$prefix.fa"
  grep -q '^SpeciesTree :=' "$run/parameters.drw" || echo "  WARNING: no active SpeciesTree line in parameters.drw"

  SUBMIT+=("$geneset")   # set up and ready: submit_oma_runs.sh takes these
}

{
  for entry in "${ENTRIES[@]}"; do
    read -r geneset prefix lineage <<< "$entry"
    setup_one "$geneset" "$prefix" "$lineage"
  done

  if [ ${#SUBMIT[@]} -gt 0 ]; then
    echo
    echo "Check the lineage and protein counts above. Then submit (parts 1 -> 2 -> 3 -> 4 = GO mapping, chained):"
    echo "  bash $HERE/submit_oma_runs.sh -c $OMA_CONF \\"
    # one gene set per line, joined with " \" so the command pastes whole
    last=$(( ${#SUBMIT[@]} - 1 ))
    for i in "${!SUBMIT[@]}"; do
      if [ "$i" -lt "$last" ]; then echo "    ${SUBMIT[$i]} \\"; else echo "    ${SUBMIT[$i]}"; fi
    done
  fi
} 2>&1 | tee -a "$LOG"
