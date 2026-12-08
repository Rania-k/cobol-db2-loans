# COBOL + embedded SQL loan servicing (DB2-style)

[![tests](https://github.com/Rania-k/cobol-db2-loans/actions/workflows/tests.yml/badge.svg)](https://github.com/Rania-k/cobol-db2-loans/actions/workflows/tests.yml)

End-of-day loan servicing written in **COBOL with embedded SQL** (`EXEC SQL`,
DB2-style host variables, cursors, SQLCA, COMMIT/ROLLBACK), running against
a **normalised relational database**. A **job stream modelled on TWS/OPC**
runs the jobs with dependencies; the posting job is **restartable from its
last commit**; the arrears report comes from a multi-table **SQL query with
day-past-due buckets**; the indexes were chosen from **measured query plans**
on 1.8 million rows.

This is a **learning project**, my third COBOL project after
[cobol-bank-batch](https://github.com/Rania-k/cobol-bank-batch) and
[cobol-account-services](https://github.com/Rania-k/cobol-account-services).
I have no access to a mainframe, so it runs on PostgreSQL with the Open
COBOL ESQL precompiler and GnuCOBOL; the SQL is kept close to DB2 and the
differences are documented.

*Résumé en français [plus bas](#résumé-en-français).*

## What is in it

| Topic | Where |
|---|---|
| Requirements with IDs and acceptance tests, stakeholders, **process risk analysis** | [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) |
| **Database model** (3NF, keys, CHECK constraints, design decisions, DB2 portability) | [docs/DATA_MODEL.md](docs/DATA_MODEL.md), [sql/01_ddl.sql](sql/01_ddl.sql) |
| COBOL + embedded SQL: SELECT INTO, UPDATE, INSERT, cursors, SQLCODE/SQLSTATE handling, **commit/restart** | [src/LNPOST.cbl](src/LNPOST.cbl) |
| Arrears update and report: JOIN, LEFT JOIN to a derived table, CASE buckets, GROUP BY, reconciliation | [src/LNARREAR.cbl](src/LNARREAR.cbl) |
| **Query performance analysis** with EXPLAIN ANALYZE: one index kept, two rejected, with numbers | [docs/PERFORMANCE.md](docs/PERFORMANCE.md) |
| Job stream with predecessors, max return codes, hold and rerun (TWS/OPC concepts) | [jobs/LOANEOD.jobstream](jobs/LOANEOD.jobstream), [scheduler.sh](scheduler.sh) |
| Illustrative z/OS JCL: DB2 precompile, BIND PACKAGE/PLAN, IKJEFT01 | [jcl/LOANEOD.jcl](jcl/LOANEOD.jcl) |
| Design, tests and troubleshooting notes | [docs/DESIGN.md](docs/DESIGN.md) |
| 22 end-to-end checks on a real database in GitHub Actions | [tests/run_tests.sh](tests/run_tests.sh) |

## Sample report

```
ARREARS BY PRODUCT AND RISK GRADE (OPEN AND DEFAULTED  LOANS)
PRODUCT GRADE  LOANS   OUTSTANDING BALANCE              1-30 DAYS     31-60     61-90  OVER 90
  CAR     A      1            11,400.00          0.00      0.00      0.00      0.00
  CAR     B      1             8,100.00          0.00      0.00      0.00      0.00
  MTG     A      1            98,200.00          0.00      0.00      0.00      0.00
  MTG     D      1            85,000.00        700.00      0.00      0.00      0.00
  PER     D      1             3,000.00          0.00    250.00    250.00    250.00
  TOT            5           205,700.00        700.00    250.00    250.00    250.00
...
  PAYMENT RECORDS IN (LNPOST)                11
  PAYMENTS POSTED / AMOUNT                    5           3,300.00
  PAYMENTS REJECTED                           6
RECONCILIATION: OK  (IN = POSTED + REJECTED)
```

Full report: [docs/sample_arrears_report.txt](docs/sample_arrears_report.txt).

## Restart in one picture

```
run 1: rec 1 2 3 [COMMIT] 4 5 ✗ abend  -> DB rolls back 4-5, BATCH_CONTROL = 3 / R
run 2: skip 1 2 3, rec 4 ... 11 [COMMIT] -> same final state as a run with no failure
```

## Run it

Needs GnuCOBOL 3.x, PostgreSQL and [Open COBOL ESQL](https://github.com/opensourcecobol/Open-COBOL-ESQL)
(see `.github/workflows/tests.yml` for the exact build steps).

```bash
make                 # precompile (ocesql) + compile (cobc)
make db              # create schema and sample data
make run             # run the LOANEOD job stream for 2026-12-31
make test            # 5 test cases, 22 checks
```

Connection settings are in `scripts/env.sh` (overridable by environment).

---

## Résumé en français

**Gestion de prêts en COBOL avec SQL embarqué (style DB2)** : projet
d'apprentissage exécuté sur PostgreSQL avec le précompilateur Open COBOL ESQL.

* **Programmes COBOL avec SQL embarqué** : SELECT INTO, mises à jour,
  curseurs, gestion de SQLCODE/SQLSTATE, COMMIT/ROLLBACK, et **reprise après
  incident** à partir du dernier commit.
* **Modélisation de base de données** normalisée (3NF), contraintes et
  index, avec les écarts PostgreSQL / DB2 documentés.
* **Requêtes SQL complexes** (jointures, table dérivée, tranches de retard
  avec CASE) et **analyse de performance** mesurée sur 1,8 million de lignes.
* **Chaîne de traitements** inspirée de TWS/OPC : dépendances, codes retour,
  mise en attente et relance du job en échec.
* **Cahier des exigences avec analyse des risques du processus**, document
  de conception, exemple de JCL z/OS (précompilation DB2, BIND) et
  **22 contrôles automatisés** sur une vraie base de données.

## License

MIT, see [LICENSE](LICENSE).
