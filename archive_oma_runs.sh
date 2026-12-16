#!/usr/bin/bash
# Copies finished OMA runs from the run folders (OMA_V2) to their final location (OMA_ARCHIVE in oma.conf),
# keeping what MOOP reads plus the per-group FASTA folders, and writes a README.md per run.
# Nothing in the run folder is changed or deleted.
#
#   bash archive_oma_runs.sh <organism>/<genome>/<geneset> [DEST_REL]
#   bash archive_oma_runs.sh -f LIST          LIST: "<organism>/<genome>/<geneset> [DEST_REL]" per line
#   bash archive_oma_runs.sh --all            every finished run under OMA_V2 + the templates' reference runs
#
# DEST_REL  path under OMA_ARCHIVE when it differs from the run's (e.g. a gene set renamed after the run).
#
# Per run, in OMA_ARCHIVE/<DEST_REL>/:
#   Output/                 all of the run's Output/, except the two FASTA folders, which become
#   Output/HOGFasta.tar.gz, Output/OrthologousGroupsFasta.tar.gz    (one file each instead of ~58,000)
#   DB/, parameters.drw, README.exportedAllAll, REFERENCE_GENOME.txt (if any)
#   mapGO/                  go.tsv (the build reads it) and <CODE>.GO.tsv
#   provenance/             oma-part*.sh, make_oma_db_files.log, slurm/ logs, submitted.txt, mapGO_done.txt
#   README.md               where it came from, versions, dates, job ids, file counts
# A run counts as finished when Output/HierarchicalGroups.orthoxml and mapGO/*.GO.tsv exist (or it has
# REFERENCE_GENOME.txt). Each copy is checked (file counts, tar listings, sizes) before README.md is written;
# a run whose README.md exists is skipped (FORCE=1 redoes it).
set -uo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
OMA_CONF=${OMA_CONF:-$HERE/oma.conf}
[ -r "$OMA_CONF" ] || { echo "ERROR: no settings file $OMA_CONF (copy oma.conf.example to oma.conf)" >&2; exit 1; }
# shellcheck disable=SC1090
source "$OMA_CONF"
OMA_TEMPLATES=${OMA_TEMPLATES:-$OMA_V2/OMA_TEMPLATE_RUNS}
[ -n "${OMA_ARCHIVE:-}" ] || { echo "ERROR: OMA_ARCHIVE not set in $OMA_CONF" >&2; exit 1; }
MOOP_OMA_VERSION=$(git -C "$HERE" describe --always --dirty 2>/dev/null || echo unknown)
FASTA_DIRS=(HOGFasta OrthologousGroupsFasta)

usage() { sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }

## ENTRIES: "src_abs dest_rel"
ENTRIES=()
case "${1:-}" in
  -f)
    [ -r "${2:-}" ] || { echo "ERROR: list file '${2:-}' missing"; exit 1; }
    while IFS= read -r line; do
      line=${line%%#*}
      read -r rel dest _ <<< "$line"
      [ -n "${rel:-}" ] && ENTRIES+=("$OMA_V2/${rel%/} ${dest:-${rel%/}}")
    done < "$2" ;;
  --all)
    for p in "$OMA_V2"/*/*/*/parameters.drw; do
      run=$(dirname "$p"); rel=${run#"$OMA_V2"/}
      [[ $rel == OMA_TEMPLATE_RUNS/* ]] && continue
      ENTRIES+=("$run $rel")
    done
    for run in "$OMA_TEMPLATES"/*/reference_run; do
      [ -d "$run" ] && ENTRIES+=("$run reference_runs/$(basename "$(dirname "$run")")")
    done ;;
  ''|-*) usage ;;
  *) ENTRIES+=("$OMA_V2/${1%/} ${2:-${1%/}}") ;;
esac

## newest/oldest mtime of a set of files, as a date
when() { [ $# -gt 0 ] && stat -c '%Y' "$@" 2>/dev/null | sort -n | sed -n "${WHICH}p" | xargs -r -I{} date -d @{} '+%F %H:%M'; }

archive_one() {
  local src=$1 rel=$2 dest="$OMA_ARCHIVE/$2" d f
  if [ -e "$dest/README.md" ] && [ -z "${FORCE:-}" ]; then echo "$rel: already archived, skipped"; return 0; fi
  if [ ! -e "$src/REFERENCE_GENOME.txt" ]; then
    if [ ! -s "$src/Output/HierarchicalGroups.orthoxml" ] || ! compgen -G "$src/mapGO/*.GO.tsv" > /dev/null; then
      echo "$rel: SKIPPED, not finished (no Output/HierarchicalGroups.orthoxml or mapGO/*.GO.tsv)"; return 0
    fi
  fi
  rm -f "$dest/README.md"
  mkdir -p "$dest/provenance" || { echo "$rel: FAILED, cannot make $dest"; return 1; }

  ## Output/ without the FASTA folders (-L: some runs have Output symlinked in from elsewhere)
  if [ -d "$src/Output" ]; then
    local excl=(); for d in "${FASTA_DIRS[@]}"; do excl+=(--exclude="/$d"); done
    rsync -aL "${excl[@]}" "$src/Output/" "$dest/Output/" || { echo "$rel: FAILED, rsync Output"; return 1; }
    for d in "${FASTA_DIRS[@]}"; do
      [ -d "$src/Output/$d" ] || continue
      tar -C "$(readlink -f "$src/Output")" -czf "$dest/Output/$d.tar.gz.tmp" "$d" \
        && mv "$dest/Output/$d.tar.gz.tmp" "$dest/Output/$d.tar.gz" || { echo "$rel: FAILED, tar $d"; return 1; }
    done
  fi
  [ -d "$src/DB" ] && { rsync -aL "$src/DB/" "$dest/DB/" || { echo "$rel: FAILED, rsync DB"; return 1; }; }
  for f in parameters.drw README.exportedAllAll REFERENCE_GENOME.txt; do
    [ -e "$src/$f" ] && { cp -pL "$src/$f" "$dest/" || { echo "$rel: FAILED, copy $f"; return 1; }; }
  done
  if [ -d "$src/mapGO" ]; then
    mkdir -p "$dest/mapGO"
    for f in "$src"/mapGO/go.tsv "$src"/mapGO/*.GO.tsv; do [ -e "$f" ] && cp -pL "$f" "$dest/mapGO/"; done
  fi
  for f in "$src"/oma-part*.sh "$src"/make_oma_db_files.log "$src"/mapGO_done.txt "$src"/slurm/submitted.txt; do
    [ -e "$f" ] && cp -pL "$f" "$dest/provenance/"
  done
  [ -d "$src/slurm" ] && rsync -aL --exclude=submitted.txt "$src/slurm/" "$dest/provenance/slurm/"

  ## checks: same files as the source (minus FASTA folders), tar listings = source files, same total size
  local n_src n_dest n_tar n_fa problems=()
  if [ -d "$src/Output" ]; then
    local not_fasta=(); for d in "${FASTA_DIRS[@]}"; do not_fasta+=(-not -path "./$d/*"); done
    n_src=$(cd -P "$src/Output" && find . -type f "${not_fasta[@]}" | wc -l)
    n_dest=$(cd "$dest/Output" && find . -type f -not -name '*.tar.gz' | wc -l)
    [ "$n_src" = "$n_dest" ] || problems+=("Output files: $n_src in run, $n_dest copied")
    for d in "${FASTA_DIRS[@]}"; do
      [ -d "$src/Output/$d" ] || continue
      n_fa=$(find -L "$src/Output/$d" -type f | wc -l)
      n_tar=$(tar -tzf "$dest/Output/$d.tar.gz" | grep -vc '/$')
      [ "$n_fa" = "$n_tar" ] || problems+=("$d: $n_fa files in run, $n_tar in tar")
    done
  fi
  if [ -d "$src/DB" ]; then
    [ "$(du -sbL "$src/DB" | cut -f1)" = "$(du -sb "$dest/DB" | cut -f1)" ] || problems+=("DB size differs")
  fi
  if [ ${#problems[@]} -gt 0 ]; then
    printf '%s: FAILED CHECK: %s\n' "$rel" "${problems[@]}"; return 1
  fi

  write_readme "$src" "$rel" "$dest" "${n_src:-0}"
  echo "$rel: archived ($(du -sh "$dest" | cut -f1))"
}

write_readme() {
  local src=$1 rel=$2 dest=$3 n_out=$4
  local code template tree lineage proteins oma_bin
  code=$(ls "$src"/DB/*.fa 2>/dev/null | xargs -rn1 basename | sed 's/\.fa$//' | grep -vxF -f <(ls "$OMA_TEMPLATES"/*/OMA.2.7.0/DB/*.fa | xargs -n1 basename | sed 's/\.fa$//' | sort -u) | head -1)
  template=$(sed -n 's/^OMA template:[[:space:]]*//p' "$src/README.exportedAllAll" 2>/dev/null | head -1)
  tree=$(sed -n "s/^SpeciesTree := '\(.*\)';.*/\1/p" "$src/parameters.drw" 2>/dev/null | head -1)
  lineage=$(sed -n 's/^ *lineage: //p' "$src/make_oma_db_files.log" 2>/dev/null | head -1)
  proteins=$(grep -m1 -o 'wrote DB/[^ ]* ([0-9]* proteins' "$src/make_oma_db_files.log" 2>/dev/null | grep -o '[0-9]* proteins')
  [ -z "$proteins" ] && [ -n "$code" ] && [ -s "$src/DB/$code.fa" ] && proteins="$(grep -c '^>' "$src/DB/$code.fa") proteins"
  oma_bin=$(sed -n 's/^OMA=//p' "$src"/oma-part1.sh 2>/dev/null | head -1)
  local p1=("$src"/slurm/oma1-*.log) p3=("$src"/slurm/oma3.*.out) go=("$src"/mapGO/*.GO.tsv)
  local started finished mapgo jobs
  started=$(WHICH=1 when "${p1[@]}"); finished=$(WHICH='$' when "${p3[@]}"); mapgo=$(WHICH='$' when "${go[@]}")
  jobs=$(ls "$src"/slurm 2>/dev/null | grep -o '[0-9]\{6,\}' | sort -un | tr '\n' ' ')

  {
    echo "# OMA run: $rel"
    echo
    echo "Copied here $(date '+%F %H:%M') by moop-oma archive_oma_runs.sh (moop-oma $MOOP_OMA_VERSION)."
    echo
    echo "| | |"
    echo "|---|---|"
    echo "| Run folder (source) | \`$(readlink -f "$src")\` |"
    [ -e "$src/REFERENCE_GENOME.txt" ] && echo "| Reference genome | yes: no run of its own, see REFERENCE_GENOME.txt |"
    echo "| OMA genome code | ${code:--} |"
    [[ $rel == reference_runs/* ]] || echo "| Input gene set | \`$GENOMES/${rel}\` (protein.aa.fa, protein2gene.txt) |"
    echo "| Proteins in DB/ | ${proteins:--} |"
    echo "| Lineage (species tree row) | ${lineage:--} |"
    echo "| Species tree | \`${tree:--}\` |"
    echo "| OMA | standalone 2.7.0 (\`${oma_bin:-$OMA_BIN/oma}\`) |"
    echo "| Template (reference genomes) | ${template:--} |"
    echo "| Part 1 started | ${started:--} |"
    echo "| Part 3 finished | ${finished:--} |"
    echo "| mapGO run | ${mapgo:--} |"
    echo "| Slurm job ids | ${jobs:--} |"
    echo
    echo "## Code"
    echo
    echo "Set up with make_oma_db_files.pl / setup_oma_runs.sh: moop-oma (github.com/MOOPGDB/moop-oma) from 2026-12-16;"
    echo "before that the same scripts in srobb1/moop config/oma (from 2026-11-12) or OMA_v2/OMA_TEMPLATE_RUNS."
    echo "The part 1-3 job scripts the run used are in provenance/. Method: moop-oma METHODS.md."
    echo
    echo "## Files"
    echo
    echo "- \`Output/\`: OMA output ($n_out files). The two per-group FASTA folders are packed:"
    echo "  \`Output/HOGFasta.tar.gz\`, \`Output/OrthologousGroupsFasta.tar.gz\`"
    echo "  (unpack: \`tar -xzf Output/HOGFasta.tar.gz -C Output/\`)."
    echo "- \`DB/\`: the genomes OMA compared (the target's \`<CODE>.fa\` + \`.splice\`, and the reference genomes)."
    echo "- \`parameters.drw\`: OMA settings incl. the species tree. \`README.exportedAllAll\`: the template's export notes."
    echo "- \`mapGO/\`: \`go.tsv\` (GO names, read by the MOOP build), \`<CODE>.GO.tsv\` (GO per protein)."
    echo "- \`provenance/\`: job scripts, make_oma_db_files.log, Slurm logs."
    echo
    echo "MOOP reads: Output/{OrthologousGroups.txt, PairwiseOrthologs/, HierarchicalGroups.orthoxml,"
    echo "Map-SeqNum-ID.txt, gene_function.gaf}, DB/, mapGO/go.tsv, README.exportedAllAll."
  } > "$dest/README.md"
}

## in a Slurm array, task i of n takes runs i, i+n, i+2n, ...
TASK=${SLURM_ARRAY_TASK_ID:-1}; NTASKS=${SLURM_ARRAY_TASK_COUNT:-1}
n_ok=0; failed=(); i=0
for entry in "${ENTRIES[@]}"; do
  i=$((i+1)); [ $(( (i-1) % NTASKS )) -eq $((TASK-1)) ] || continue
  read -r src rel <<< "$entry"
  if archive_one "$src" "$rel"; then n_ok=$((n_ok+1)); else failed+=("$rel"); fi
done
echo "== done (task $TASK of $NTASKS): $n_ok archived or skipped, ${#failed[@]} failed"
[ ${#failed[@]} -eq 0 ] || printf '   %s\n' "${failed[@]}"
[ ${#failed[@]} -eq 0 ]
