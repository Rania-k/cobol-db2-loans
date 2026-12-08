#!/usr/bin/env bash
# INPUTCHK - file dependency: the bank payment file must exist and not
# be empty before LNPOST may start (like an OPC special resource / TWS
# file dependency). RC 0 = present, RC 8 = missing.
f="${PAYIN_FILE:?PAYIN_FILE not set}"
if [ -s "$f" ]; then
  echo "INPUTCHK  PAYMENT FILE PRESENT: $(wc -l < "$f") RECORDS"; exit 0
fi
echo "INPUTCHK  *** PAYMENT FILE MISSING OR EMPTY: $f ***"; exit 8
