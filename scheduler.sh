#!/usr/bin/env bash
# =====================================================================
# scheduler.sh - a minimal job-stream runner modelled on TWS/OPC ideas
#
#   ./scheduler.sh <jobstream file>      run (or rerun) the stream
#
# - Jobs run in order; a job starts only when every predecessor in
#   FOLLOWS ended successfully (RC <= its MAXRC).
# - A job with RC > MAXRC ends in ABEND; its successors stay HOLD.
# - State is kept per stream and RUN_DATE. Running the stream again
#   reruns only jobs that are not SUCC (rerun from the failed job).
# - Prints a status table at the end, like "conman showjobs".
# Exit code: 0 if all jobs SUCC, 8 otherwise.
# =====================================================================
set -u
export ROOT="$(cd "$(dirname "$0")" && pwd)"
source "$ROOT/scripts/env.sh"
export WORK="${WORK:-$ROOT/work}"
export PAYIN_FILE="${PAYIN_FILE:-$ROOT/data/payments_${RUN_DATE//-/}.dat}"
STREAM_FILE="$1"
mkdir -p "$WORK"
STREAM=$(awk '$1=="SCHEDULE"{print $2}' "$STREAM_FILE")
STATE="$WORK/${STREAM}_${RUN_DATE}.state"
touch "$STATE"
declare -A STATUS RC
while read -r j s r; do STATUS[$j]=$s; RC[$j]=$r; done < "$STATE"

echo "SCHEDULER STREAM $STREAM  RUN_DATE $RUN_DATE"
ORDER=()
while read -r kw job script follows maxrc; do
  [ "$kw" = "JOB" ] || continue
  ORDER+=("$job")
  if [ "${STATUS[$job]:-}" = "SUCC" ]; then
    echo "  $job already SUCC - not rerun"; continue
  fi
  ready=1
  if [ "$follows" != "-" ]; then
    for p in ${follows//,/ }; do
      [ "${STATUS[$p]:-}" = "SUCC" ] || ready=0
    done
  fi
  if [ $ready = 0 ]; then
    STATUS[$job]=HOLD; RC[$job]=-; continue
  fi
  echo "  START $job"
  bash "$ROOT/$script" 2>&1 | sed "s/^/    /"
  rc=${PIPESTATUS[0]}
  RC[$job]=$rc
  if [ "$rc" -le "$maxrc" ]; then STATUS[$job]=SUCC; else STATUS[$job]=ABEND; fi
  echo "  END   $job RC=$rc ${STATUS[$job]}"
done < "$STREAM_FILE"

: > "$STATE"; all=0
printf '\n  %-10s %-6s %s\n' JOB STATE RC
for j in "${ORDER[@]}"; do
  printf '  %-10s %-6s %s\n' "$j" "${STATUS[$j]}" "${RC[$j]}"
  echo "$j ${STATUS[$j]} ${RC[$j]}" >> "$STATE"
  [ "${STATUS[$j]}" = "SUCC" ] || all=8
done
exit $all
