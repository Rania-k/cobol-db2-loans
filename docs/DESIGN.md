# Design and implementation document

Related documents: [REQUIREMENTS.md](REQUIREMENTS.md) (requirements and
process risk analysis), [DATA_MODEL.md](DATA_MODEL.md) (database model),
[PERFORMANCE.md](PERFORMANCE.md) (query tuning).

## 1. Components

| Component | Role |
|---|---|
| `src/LNPOST.cbl` | COBOL + embedded SQL: posts the day's payments, commit/restart |
| `src/LNARREAR.cbl` | COBOL + embedded SQL: marks late instalments and defaults, prints the arrears report with a cursor |
| `sql/01_ddl.sql`, `sql/02_seed.sql` | Schema and sample portfolio |
| `jobs/LOANEOD.jobstream` + `scheduler.sh` | Job stream modelled on TWS/OPC: INPUTCHK → LNPOST → LNARREAR |
| `jcl/LOANEOD.jcl` | Illustrative z/OS JCL: DB2 precompile, BIND, run under IKJEFT01 |
| `tests/run_tests.sh` | End-to-end tests on a real PostgreSQL database |

Build chain: `ocesql` (Open COBOL ESQL) turns `EXEC SQL` blocks into calls
to its runtime library, like the DB2 precompiler; GnuCOBOL then compiles
and links the program (`make`).

## 2. LNPOST: posting with commit/restart

```
for each payment record (record number N):
    if N <= last committed record        -> skip (restart)
    validate amount and date             -> E004 / E006
    SELECT loan                          -> E001 not found / E002 closed / E008 > balance
    SELECT COUNT(*) FROM PAYMENT_LOG     -> E005 reference already posted
    SELECT oldest open instalment        -> E007 none / E003 amount differs
    UPDATE INSTALMENT, UPDATE LOAN, INSERT PAYMENT_LOG
       or INSERT PAYMENT_REJECT
    every COMMIT_EVERY records: UPDATE BATCH_CONTROL SET LAST_REC_NO = N; COMMIT
end: BATCH_CONTROL status 'C'; COMMIT
```

**Why it is restartable.** The postings, the rejects and the restart
position are all in the database and are committed together. If the job
fails, the database rolls back to the last commit, so the restart position
always matches the data. On the next run LNPOST finds BATCH_CONTROL in
status `R` and skips the records already committed. Status `C` means the
day is complete; LNPOST ends with RC 4 and changes nothing.

`ABEND_AFTER=n` makes the job fail at record *n* **before** its commit, to
test this. TC03 fails after record 5 with a commit every 3 records: records
4 and 5 are rolled back, the rerun restarts after record 3, and the final
database state is identical to a run without failure.

**SQL error handling.** Every statement is followed by a check of
`SQLCODE`; 100 (not found) is handled where it is a business case. Any
other non-zero code prints the statement name, SQLCODE, SQLSTATE and
message, rolls back, disconnects and ends with RC 16.

## 3. LNARREAR: arrears update and report

1. One unit of work: unpaid instalments due before the run date → `L`;
   loans with an instalment more than 90 days late → `D`. Row counts come
   from `SQLERRD(3)`.
2. Cursor `ARR_CUR`: LOAN ⋈ CUSTOMER ⟕ derived table of overdue amounts
   per loan, with `CASE` expressions for the 1-30 / 31-60 / 61-90 / 90+ day
   buckets, `GROUP BY` product and risk grade.
3. Cursor `REJ_CUR`: the day's rejects.
4. Control totals and reconciliation (RC 8 if out of balance).

Sample output: [sample_arrears_report.txt](sample_arrears_report.txt).

## 4. Job stream (TWS/OPC concepts)

`jobs/LOANEOD.jobstream` declares the jobs, their predecessors (`FOLLOWS`)
and the highest acceptable return code (`MAXRC`). `scheduler.sh`:

* runs a job only when all predecessors ended `SUCC`;
* marks a job `ABEND` when its RC is above MAXRC and leaves successors in
  `HOLD`;
* keeps the state per stream and run date, so running the stream again
  reruns only the jobs that did not end `SUCC` (rerun from the failed job);
* `INPUTCHK` is a file dependency: no payment file, no posting.

This is a small imitation to practise the concepts (dependencies, return
code rules, hold, rerun), not a replacement for a real scheduler.

## 5. Tests

`make test` (22 checks, run by GitHub Actions against a PostgreSQL 16
service container):

| Case | What is proved |
|---|---|
| TC01 | Whole stream: database state equals the hand-calculated expected state; report buckets, totals and reconciliation |
| TC02 | Running a completed day again changes nothing |
| TC03 | Abend at record 5 → rollback to record 3 → restart → identical final state |
| TC04 | Missing payment file: INPUTCHK abends, LNPOST held, no data changed |
| TC05 | Wrong database password: RC 16 with the SQL error printed |

## 6. Troubleshooting notes

* **Duplicate key on PostgreSQL vs DB2.** My first idea was to insert into
  PAYMENT_LOG and catch the duplicate-key error (DB2 SQLCODE -803). On
  PostgreSQL a failed statement aborts the whole transaction, which would
  have rolled back the other payments in the same commit interval. I check
  with `SELECT COUNT(*)` first instead.
* **Precompiler build in CI.** Building ocesql from a fresh clone failed
  with `aclocal-1.16: command not found` because git does not keep file
  timestamps, so make wanted to regenerate the autotools files. Fix:
  `autoreconf -fi` before `./configure`.
* **`module 'OCESQLConnect' not found` at run time.** The programs compiled
  but every SQL call failed: GnuCOBOL resolves `CALL "literal"` dynamically
  by default and did not look inside the linked library. Compiling with
  `-fstatic-call` links the calls directly. Note that a COBOL runtime error
  returns a low return code, so the scheduler first reported the job as
  successful; the database-state tests caught it.
