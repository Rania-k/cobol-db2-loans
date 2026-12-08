#!/usr/bin/env bash
mkdir -p "$WORK"
export DD_ARRRPT="$WORK/arrears_report_${RUN_DATE}.txt"
exec "$ROOT/bin/LNARREAR"
