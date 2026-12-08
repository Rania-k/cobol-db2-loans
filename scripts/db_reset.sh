#!/usr/bin/env bash
# Drop and recreate the schema, then load the sample portfolio.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/scripts/env.sh"
psql -q -X -v ON_ERROR_STOP=1 -f "$ROOT/sql/01_ddl.sql" 2>&1 | grep -v NOTICE || true
psql -q -X -v ON_ERROR_STOP=1 -f "$ROOT/sql/02_seed.sql"
echo "DATABASE RESET: $PGDATABASE"
