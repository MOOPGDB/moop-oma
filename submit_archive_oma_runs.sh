#!/usr/bin/bash
# Submits archive_oma_runs.sh as a Slurm array (default 10 tasks, each takes every 10th run).
#   bash submit_archive_oma_runs.sh [-c oma.conf] --all     or   -f LIST
# Logs: $OMA_TEMPLATES/archive_logs/. Job name: OMA_ARCHIVE_JOB_NAME (default oma_archive_<user>).
set -euo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# settings: -c/--conf FILE, else ./oma.conf (lib/conf.sh)
source "$HERE/lib/conf.sh"; find_conf oma.conf "$@"; set -- "${ARGS[@]}"; OMA_CONF=$CONF
# shellcheck disable=SC1090
source "$OMA_CONF"
OMA_TEMPLATES=${OMA_TEMPLATES:-$OMA_V2/OMA_TEMPLATE_RUNS}
[ $# -gt 0 ] || { sed -n '2,4p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
LOGS=$OMA_TEMPLATES/archive_logs; mkdir -p "$LOGS"
args=$(printf "'%s' " "$@")
sbatch --job-name="${OMA_ARCHIVE_JOB_NAME:-oma_archive_$USER}" --array=1-"${TASKS:-10}" \
  --cpus-per-task=1 --mem=4G --time=24:00:00 --output="$LOGS/archive_%A_%a.log" \
  --wrap="bash '$HERE/archive_oma_runs.sh' --conf '$OMA_CONF' $args"
