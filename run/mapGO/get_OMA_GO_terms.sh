#!/bin/sh
# stop at the first failed step (a failed download must not leave an empty go.tsv)
set -e

if [ -z "$1" ]; then
    echo "Error: Provide the short OMA prefix used for your organism of interest. See the names of the FASTA files in the DB dir. Example DanRer.fa would be DanRer" >&2
    exit 1
fi

echo "OMA Organism Name provided: $1"

MYORG=$1

# the helper scripts sit next to this one (setup_oma_runs.sh copies them into each run's mapGO/)
HERE=$(cd "$(dirname "$0")" && pwd)


curl -fsSL --retry 3 -o go.obo http://purl.obolibrary.org/obo/go.obo
[ -s go.obo ] || { echo "ERROR: go.obo download is empty" >&2; exit 1; }
perl  $HERE/get_id_and_names.pl go.obo > go.tsv

perl $HERE/assign_GO.pl $MYORG > $MYORG.GO.tsv
