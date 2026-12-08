# Query performance analysis

Measured on PostgreSQL 16 on a generated portfolio of **20,000 customers,
50,000 loans and 1,800,000 instalments** (36 per loan), statistics
collected with `ANALYZE`, each query run 3 times with
`EXPLAIN (ANALYZE, BUFFERS)`. Times are from a small cloud container, so
only the comparisons matter, not the absolute values.

## 1. "Oldest unpaid instalment of a loan" (LNPOST, once per payment)

```sql
SELECT INST_NO, AMOUNT_DUE FROM INSTALMENT
 WHERE LOAN_ID = :id AND INST_STATUS IN ('P','L')
 ORDER BY DUE_DATE FETCH FIRST 1 ROW ONLY
```

| Access path | Buffers read | Time (3 runs) |
|---|---|---|
| Primary key (LOAN_ID, INST_NO) only: reads all 36 rows of the loan, filters 20, sorts | 42 | 0.27 / 0.23 / 0.29 ms |
| **+ IX_INST_OPEN (LOAN_ID, INST_STATUS, DUE_DATE)** | **25** | **0.18 / 0.18 / 0.16 ms** |

About 40% fewer pages and ~35% less time per payment. At 100,000 payments a
night this is the query that runs most, so the index was **kept**.

## 2. Arrears report (LNARREAR, once per night)

The cursor joins LOAN, CUSTOMER and a derived table that sums overdue
instalments into day buckets.

| Option tried | Plan for INSTALMENT | Time (3 runs) |
|---|---|---|
| No extra index | Parallel sequential scan (60,000 of 1.8 M rows qualify) | 182 / 163 / 197 ms |
| Covering index (INST_STATUS, DUE_DATE) INCLUDE (LOAN_ID, AMOUNT_DUE) | **Not used**: the optimizer still chose the sequential scan | 315 / 226 / 166 ms |

The report reads the whole portfolio, so a scan is the right plan; the index
would only cost space and slow every update. **Not adopted.**

## 3. Marking late instalments (LNARREAR update)

```sql
UPDATE INSTALMENT SET INST_STATUS = 'L'
 WHERE INST_STATUS = 'P' AND DUE_DATE < :run
```

| Option | Finding the rows | Whole statement |
|---|---|---|
| No extra index | Seq scan, 146 ms | 822–1,180 ms |
| Index (INST_STATUS, DUE_DATE) | Bitmap index scan, 24 ms | 818–890 ms |

Finding the 60,000 rows becomes 6× faster, but the statement time is
dominated by writing the rows and maintaining the other indexes, so the
total barely changes. **Not adopted**: an index that helps one nightly
statement by a few percent is not worth slowing every payment update.

## Lessons

* Measure the whole statement, not just the access path.
* An index that the optimizer does not use (report) or that saves little
  (update) is pure cost.
* The query that runs once per input record is where an index pays off.

On DB2 the same analysis would use `EXPLAIN` into `PLAN_TABLE` and the
access path (MATCHCOLS, INDEXONLY, SORTN/SORTC) instead of PostgreSQL's
plan output.
