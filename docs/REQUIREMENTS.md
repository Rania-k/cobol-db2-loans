# Requirements and process risk analysis: loan payment end-of-day

This is the requirements document I wrote **before** coding, then kept up to
date. Each requirement has an ID, a priority and the test that proves it
(see `tests/run_tests.sh`). It is a learning project: the "business" is
imagined, but the requirements are written the way a bank's IT team would
receive them.

## 1. Context

The loan servicing department receives one file of customer repayments from
the bank every working day. Overnight, the payments must be applied to the
loans, overdue instalments must be identified, and the arrears team needs a
report at 08:00 showing what is overdue, by product and customer risk grade.

Stakeholders: loan servicing (owner of the process), arrears/collections
team (report users), risk management (default flag), IT operations (runs
the batch), audit (traceability).

## 2. Functional requirements

| ID | Requirement | Priority | Proved by |
|---|---|---|---|
| FR-01 | Each payment record (reference, loan, date, amount) is applied to the **oldest unpaid instalment** of the loan. | Must | TC01 state |
| FR-02 | The amount must equal the instalment amount; otherwise the payment is rejected (no partial payments in this release). | Must | TC01 E003 |
| FR-03 | A payment for an unknown loan (E001) or a closed loan (E002) is rejected. | Must | TC01 |
| FR-04 | A zero/missing amount (E004) or an invalid date (E006) is rejected. | Must | TC01 |
| FR-05 | A bank reference already posted is rejected (E005); a payment can never be applied twice. | Must | TC01, TC02 |
| FR-06 | The loan balance is reduced by every accepted payment. | Must | TC01 state |
| FR-07 | Instalments due before the run date and still unpaid become **late**. | Must | TC01 report |
| FR-08 | A loan with an instalment more than 90 days late is flagged **defaulted**. | Must | TC01 report |
| FR-09 | The arrears report shows, per product and risk grade: number of loans, outstanding balance and overdue amounts in 1-30 / 31-60 / 61-90 / 90+ day buckets, plus a total line. | Must | TC01 report |
| FR-10 | Every rejected payment appears in the report with record number, reference, loan, code and reason. | Must | TC01 report |
| FR-11 | The report reconciles: records in = posted + rejected; otherwise RC 8. | Must | TC01 report |

## 3. Non-functional requirements

| ID | Requirement | Proved by |
|---|---|---|
| NFR-01 | **Restartable**: if the posting job fails, it can be rerun and gives exactly the same result as a run without failure; no payment is lost or posted twice. | TC03 |
| NFR-02 | **Rerunnable**: running a completed day again changes nothing. | TC02 |
| NFR-03 | The posting job does not start if the payment file is missing; the report job does not start if posting failed. | TC04, TC03 |
| NFR-04 | Any unexpected SQL error stops the job with RC 16, rolls back the open unit of work and prints the SQLCODE/SQLSTATE. | TC05 |
| NFR-05 | Return codes: 0 ok, 4 warning (rejects / nothing to do), 8 error, 12 simulated abend, 16 severe. | all |
| NFR-06 | Per-payment database access must stay fast at production volume (target: < 1 ms per lookup with 1.8 M instalments). | docs/PERFORMANCE.md |
| NFR-07 | All money columns are DECIMAL; amounts are never added across loans in floating point. | schema review |

## 4. Process risk analysis

Likelihood (L) and impact (I) are scored 1 (low) to 3 (high); risk = L × I.

| # | Risk in the process | L | I | Risk | Control built into the design |
|---|---|---|---|---|---|
| R1 | The job fails half-way and is rerun from the start: payments posted twice, customers charged twice. | 2 | 3 | **6** | Commit every N records with the position saved in BATCH_CONTROL in the same unit of work; restart skips committed records (NFR-01, TC03). |
| R2 | The bank sends the same payment twice (same reference). | 2 | 3 | **6** | Unique PAY_REF in PAYMENT_LOG, checked before posting (FR-05). |
| R3 | A payment is silently dropped (neither posted nor rejected). | 1 | 3 | 3 | Every record ends in PAYMENT_LOG or PAYMENT_REJECT; report reconciliation fails with RC 8 otherwise (FR-11). |
| R4 | Payment file missing or late; posting runs on nothing and the report shows false arrears. | 2 | 2 | 4 | INPUTCHK file dependency; successors are held (NFR-03, TC04). |
| R5 | Report produced after a failed posting, so arrears are overstated. | 2 | 2 | 4 | LNARREAR FOLLOWS LNPOST in the job stream; held on ABEND (TC03). |
| R6 | Database unavailable or credentials wrong. | 1 | 2 | 2 | CONNECT checked, RC 16, scheduler shows ABEND (NFR-04, TC05). |
| R7 | Slow lookups as the portfolio grows push the batch past its window. | 2 | 2 | 4 | Index chosen from measurements (NFR-06, PERFORMANCE.md). |
| R8 | Partial payments arrive (not supported). | 3 | 1 | 3 | Rejected with E003 and listed for manual handling; noted as a future requirement. |

## 5. Out of scope for this release

Partial and over-payments, interest calculation, multiple currencies, online
inquiry screens.
