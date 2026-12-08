#!/usr/bin/env bash
# =====================================================================
# run_tests.sh - end-to-end tests against a real PostgreSQL database.
# Every case resets the database, runs the job stream through the
# scheduler and checks return codes, database state and the report.
# =====================================================================
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/scripts/env.sh"
T="$ROOT/tests"; OUT="$T/work"
PASS=0; FAIL=0
rm -rf "$OUT"; mkdir -p "$OUT"
make -s -C "$ROOT" all >/dev/null 2>&1 || { echo "BUILD FAILED"; exit 1; }

ok()    { PASS=$((PASS+1)); echo "  PASS  $1"; }
ko()    { FAIL=$((FAIL+1)); echo "  FAIL  $1"; }
check() { if eval "$2"; then ok "$1"; else ko "$1"; fi; }
reset() { "$ROOT/scripts/db_reset.sh" >/dev/null; }
stream(){ # stream <case> [VAR=value ...] -> RC, log in <case>.log
  local c=$1; shift
  env WORK="$OUT/$c" "$@" "$ROOT/scheduler.sh" "$ROOT/jobs/LOANEOD.jobstream" \
      >> "$OUT/$c.log" 2>&1
  echo $?
}
state() { psql -X -At -f "$T/state.sql" | sed 's/ *$//'; }
sql()   { psql -X -At -c "$1"; }
RPT="arrears_report_2026-12-31.txt"

echo "TC01 end-of-day stream on the sample day"
reset
rc=$(stream tc01)
check "stream ends with all jobs SUCC"      '[ "$rc" = 0 ]'
check "LNPOST ended RC=4 (rejects present)" 'grep -q "END   LNPOST RC=4 SUCC" "$OUT/tc01.log"'
state > "$OUT/tc01.state"
check "database state matches expected"    'diff -q "$T/expected/state_after_eod.txt" "$OUT/tc01.state" >/dev/null'
check "report: reconciliation OK"          'grep -q "RECONCILIATION: OK" "$OUT/tc01/$RPT"'
check "report: 5 payments posted, 3,300.00" 'grep -Eq "PAYMENTS POSTED / AMOUNT +5 +3,300.00" "$OUT/tc01/$RPT"'
check "report: 6 payments rejected"        'grep -Eq "PAYMENTS REJECTED +6" "$OUT/tc01/$RPT"'
check "report: arrears buckets for PER/D"  'grep -Eq "PER +D +1 +3,000.00 +0.00 +250.00 +250.00 +250.00" "$OUT/tc01/$RPT"'
check "report: portfolio total line"       'grep -Eq "TOT +5 +205,700.00 +700.00 +250.00 +250.00 +250.00" "$OUT/tc01/$RPT"'
check "4 instalments marked late, 1 default" 'grep -Eq "MARKED LATE TODAY +4" "$OUT/tc01/$RPT" && grep -Eq "DEFAULTED TODAY +1" "$OUT/tc01/$RPT"'

echo "TC02 running a completed day again changes nothing"
rc=$(stream tc01)
check "scheduler does not rerun SUCC jobs"  '[ "$rc" = 0 ] && [ "$(grep -c "already SUCC" "$OUT/tc01.log")" = 3 ]'
( export DD_PAYIN="$ROOT/data/payments_20261231.dat"; "$ROOT/bin/LNPOST" > "$OUT/tc02.log" 2>&1 ); rc=$?
check "LNPOST alone gives RC=4, nothing to do" '[ "$rc" = 4 ] && grep -q "ALREADY COMPLETE" "$OUT/tc02.log"'
check "state unchanged"                    '[ "$(state)" = "$(cat "$OUT/tc01.state")" ]'

echo "TC03 abend after record 5, then restart from the last commit"
reset
rc=$(stream tc03 ABEND_AFTER=5 COMMIT_EVERY=3)
check "stream stops: LNPOST ABEND RC=12"    '[ "$rc" = 8 ] && grep -q "END   LNPOST RC=12 ABEND" "$OUT/tc03.log"'
check "LNARREAR held, not run"              'grep -Eq "LNARREAR +HOLD" "$OUT/tc03.log"'
check "control row: last commit at record 3" '[ "$(sql "SELECT LAST_REC_NO||JOB_STATUS FROM BATCH_CONTROL")" = "3R" ]'
check "records 4-5 rolled back (3 payments kept, 0 rejects)" \
  '[ "$(sql "SELECT COUNT(*) FROM PAYMENT_LOG")" = 3 ] && [ "$(sql "SELECT COUNT(*) FROM PAYMENT_REJECT")" = 0 ]'
rc=$(stream tc03 COMMIT_EVERY=3)
check "rerun of the stream completes"       '[ "$rc" = 0 ]'
check "LNPOST restarted after record 3"     'grep -q "RESTART AFTER RECORD" "$OUT/tc03.log"'
check "final state identical to TC01"       '[ "$(state)" = "$(cat "$OUT/tc01.state")" ]'

echo "TC04 payment file missing"
reset
rc=$(stream tc04 PAYIN_FILE=/nonexistent/payments.dat)
check "INPUTCHK abends, LNPOST held"        '[ "$rc" = 8 ] && grep -Eq "LNPOST +HOLD" "$OUT/tc04.log"'
check "no data changed"                     '[ "$(sql "SELECT COUNT(*) FROM PAYMENT_LOG")" = 0 ]'

echo "TC05 SQL error handling"
rc=$(stream tc05 DB_PASS=wrong-password)
check "LNPOST ends RC=16 on CONNECT failure" 'grep -q "END   LNPOST RC=16 ABEND" "$OUT/tc05.log" && grep -q "SQL ERROR" "$OUT/tc05.log"'

echo
echo "RESULT: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
