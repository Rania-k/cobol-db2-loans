#!/usr/bin/env bash
export DD_PAYIN="${PAYIN_FILE:?PAYIN_FILE not set}"
exec "$ROOT/bin/LNPOST"
