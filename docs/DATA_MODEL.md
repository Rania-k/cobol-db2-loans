# Database model

Normalised to third normal form: every non-key column depends on the key,
the whole key and nothing but the key. DDL: [sql/01_ddl.sql](../sql/01_ddl.sql).

```
 CUSTOMER 1 ───< LOAN 1 ───< INSTALMENT 1 ───o PAYMENT_LOG
 (CUST_ID)       (LOAN_ID)    (LOAN_ID,         (PAY_REF)
                               INST_NO)
 PAYMENT_REJECT (RUN_DATE, REC_NO)      BATCH_CONTROL (JOB_NAME, RUN_DATE)
```

| Table | Key | Purpose |
|---|---|---|
| CUSTOMER | CUST_ID | Borrower and **risk grade** (A best … E worst) |
| LOAN | LOAN_ID | Product (MTG/CAR/PER), principal, rate, **balance**, status A/C/D |
| INSTALMENT | LOAN_ID, INST_NO | Repayment schedule: due date, amount, status P/Y/L, which payment paid it |
| PAYMENT_LOG | PAY_REF | One row per accepted bank payment (unique reference = no double posting) |
| PAYMENT_REJECT | RUN_DATE, REC_NO | Rejected input records with reason code |
| BATCH_CONTROL | JOB_NAME, RUN_DATE | Restart position and job status, committed with the data |

## Design decisions

* **Risk grade lives on CUSTOMER, not LOAN**: it describes the borrower, and
  storing it per loan would duplicate it (2NF/3NF violation) and let two
  loans of the same customer disagree.
* **INSTALMENT has a composite key (LOAN_ID, INST_NO)**: an instalment only
  exists within its loan. PAYMENT_LOG references it with a composite
  foreign key.
* **Balance is stored, not derived**, on LOAN: in a bank the balance is the
  book of record, updated in the same unit of work as the instalment; the
  arrears report must not re-add the whole history every night.
* **CHECK constraints** encode the code lists (product, statuses, grades) and
  `BALANCE >= 0`, so bad data is refused by the database even if a program
  has a bug.
* **Rejects and restart position are tables**, not files: they are committed
  together with the postings, so after a failure the database, the rejects
  and the restart point are always consistent.
* **Indexes**: primary keys, `IX_LOAN_CUST` for customer lookups, and
  `IX_INST_OPEN (LOAN_ID, INST_STATUS, DUE_DATE)` for "oldest unpaid
  instalment of a loan" (see [PERFORMANCE.md](PERFORMANCE.md)).

## DB2 portability notes

The SQL was kept close to DB2 for z/OS. Differences, where PostgreSQL is used
in this repository:

| Here (PostgreSQL) | DB2 for z/OS |
|---|---|
| `CAST(:d AS DATE) - DUE_DATE` gives days | `DAYS(:d) - DAYS(DUE_DATE)` |
| `CAST(:d AS DATE) - 90` | `DATE(:d) - 90 DAYS` |
| A failed statement aborts the whole transaction | Only the statement fails (e.g. SQLCODE -803), the unit of work continues |
| `DROP TABLE IF EXISTS` | `DROP TABLE` (no IF EXISTS before DB2 12 FL507) |
| `FETCH FIRST 1 ROW ONLY`, `COALESCE`, `CASE`, CHECK, composite FK | same |
