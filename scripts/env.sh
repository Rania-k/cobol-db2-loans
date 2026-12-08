# Connection settings shared by the job scripts and tests.
# Override any of them in the environment.
export PGHOST="${PGHOST:-localhost}"
export PGPORT="${PGPORT:-5432}"
export PGUSER="${PGUSER:-loans}"
export PGPASSWORD="${PGPASSWORD:-loans}"
export PGDATABASE="${PGDATABASE:-loansdb}"
# ocesql connection string: database@host:port
export DB_NAME="${DB_NAME:-$PGDATABASE@$PGHOST:$PGPORT}"
export DB_USER="${DB_USER:-$PGUSER}"
export DB_PASS="${DB_PASS:-$PGPASSWORD}"
export RUN_DATE="${RUN_DATE:-2026-12-31}"
