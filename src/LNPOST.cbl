       IDENTIFICATION DIVISION.
       PROGRAM-ID. LNPOST.
      *================================================================*
      * LNPOST - POST INCOMING LOAN PAYMENTS (COBOL + EMBEDDED SQL)    *
      *                                                                *
      * FOR EACH PAYMENT IN THE BANK FILE:                             *
      *   - VALIDATE AMOUNT AND DATE                                   *
      *   - CHECK THE LOAN EXISTS AND IS NOT CLOSED                    *
      *   - REFUSE A BANK REFERENCE ALREADY POSTED                     *
      *   - PAY THE OLDEST OPEN INSTALMENT (AMOUNT MUST MATCH)         *
      *   - REDUCE THE LOAN BALANCE AND LOG THE PAYMENT                *
      * REJECTS ARE INSERTED INTO PAYMENT_REJECT.                      *
      *                                                                *
      * COMMIT / RESTART                                               *
      *   EVERY COMMIT_EVERY RECORDS THE RECORD NUMBER IS SAVED IN     *
      *   BATCH_CONTROL AND COMMITTED IN THE SAME UNIT OF WORK AS THE  *
      *   POSTINGS. IF THE JOB FAILS, THE DATABASE ROLLS BACK TO THE   *
      *   LAST COMMIT; THE NEXT RUN FINDS STATUS 'R' AND SKIPS THE     *
      *   RECORDS ALREADY COMMITTED. STATUS 'C' MEANS NOTHING TO DO.   *
      *                                                                *
      * ENV    : RUN_DATE (YYYY-MM-DD), COMMIT_EVERY (DEFAULT 3),      *
      *          DB_NAME, DB_USER, DB_PASS,                            *
      *          ABEND_AFTER (TEST ONLY: FAIL AFTER RECORD N)          *
      * INPUT  : PAYIN  - PAYMENT FILE (PAYREC)                        *
      * RC     : 0 ALL POSTED, 4 REJECTS OR NOTHING TO DO,             *
      *          12 SIMULATED ABEND, 16 SQL OR FILE ERROR              *
      *================================================================*
       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT PAY-IN ASSIGN TO PAYIN
                         ORGANIZATION IS LINE SEQUENTIAL
                         FILE STATUS  IS WS-FS.
       DATA DIVISION.
       FILE SECTION.
       FD  PAY-IN.
           COPY PAYREC.

       WORKING-STORAGE SECTION.
       01  WS-FS                   PIC X(02).
       01  WS-EOF-SW               PIC X(01) VALUE 'N'.
           88  WS-EOF                        VALUE 'Y'.
       01  WS-ENV-NUM              PIC X(05).
       01  WS-COMMIT-EVERY         PIC 9(05) VALUE 3.
       01  WS-ABEND-AFTER          PIC 9(05) VALUE ZERO.
       01  WS-SINCE-COMMIT         PIC 9(05) VALUE ZERO.
       01  WS-DATE-NUM             PIC 9(08).
       01  WS-COUNTS.
           05  WS-READ             PIC 9(07) VALUE ZERO.
           05  WS-SKIPPED          PIC 9(07) VALUE ZERO.
           05  WS-POSTED           PIC 9(07) VALUE ZERO.
           05  WS-REJECTED         PIC 9(07) VALUE ZERO.
       01  WS-SQL-WHAT             PIC X(30).
       01  WS-SQLCODE-D            PIC -9(9).

           EXEC SQL INCLUDE SQLCA END-EXEC.

           EXEC SQL BEGIN DECLARE SECTION END-EXEC.
       01  DB-NAME                 PIC X(40).
       01  DB-USER                 PIC X(20).
       01  DB-PASS                 PIC X(20).
       01  H-JOB-NAME              PIC X(08) VALUE 'LNPOST'.
       01  H-RUN-DATE              PIC X(10).
       01  H-REC-NO                PIC S9(09).
       01  H-LAST-REC-NO           PIC S9(09).
       01  H-JOB-STATUS            PIC X(01).
       01  H-PAY-REF               PIC X(08).
       01  H-LOAN-ID               PIC X(10).
       01  H-PAID-DATE             PIC X(10).
       01  H-AMOUNT                PIC S9(09)V99.
       01  H-LOAN-STATUS           PIC X(01).
       01  H-BALANCE               PIC S9(11)V99.
       01  H-INST-NO               PIC S9(04).
       01  H-AMOUNT-DUE            PIC S9(09)V99.
       01  H-COUNT                 PIC S9(09).
       01  H-REJ-CODE              PIC X(04).
       01  H-REJ-MSG               PIC X(40).
           EXEC SQL END DECLARE SECTION END-EXEC.

       PROCEDURE DIVISION.
       0000-MAIN.
           PERFORM 1000-INITIALISE
           PERFORM 2000-PROCESS UNTIL WS-EOF
           PERFORM 9000-TERMINATE
           STOP RUN.

       1000-INITIALISE.
           ACCEPT H-RUN-DATE FROM ENVIRONMENT 'RUN_DATE'
           ACCEPT DB-NAME    FROM ENVIRONMENT 'DB_NAME'
           ACCEPT DB-USER    FROM ENVIRONMENT 'DB_USER'
           ACCEPT DB-PASS    FROM ENVIRONMENT 'DB_PASS'
           MOVE SPACES TO WS-ENV-NUM
           ACCEPT WS-ENV-NUM FROM ENVIRONMENT 'COMMIT_EVERY'
           IF WS-ENV-NUM NOT = SPACES
               COMPUTE WS-COMMIT-EVERY = FUNCTION NUMVAL(WS-ENV-NUM)
           END-IF
           IF WS-COMMIT-EVERY = ZERO
               MOVE 1 TO WS-COMMIT-EVERY
           END-IF
           MOVE SPACES TO WS-ENV-NUM
           ACCEPT WS-ENV-NUM FROM ENVIRONMENT 'ABEND_AFTER'
           IF WS-ENV-NUM NOT = SPACES
               COMPUTE WS-ABEND-AFTER = FUNCTION NUMVAL(WS-ENV-NUM)
           END-IF

           EXEC SQL
               CONNECT :DB-USER IDENTIFIED BY :DB-PASS USING :DB-NAME
           END-EXEC
           MOVE 'CONNECT' TO WS-SQL-WHAT
           PERFORM 8900-CHECK-SQL

           PERFORM 1100-READ-BATCH-CONTROL
           OPEN INPUT PAY-IN
           IF WS-FS NOT = '00'
               DISPLAY 'LNPOST    *** ABORT *** CANNOT OPEN PAYIN'
               PERFORM 9900-ABORT
           END-IF.

      *----------------------------------------------------------------*
      * NO ROW      -> FRESH RUN: CREATE THE CONTROL ROW AND COMMIT    *
      * STATUS 'R'  -> RESTART: SKIP RECORDS UP TO LAST-REC-NO         *
      * STATUS 'C'  -> ALREADY COMPLETE FOR THIS DATE: RC 4            *
      *----------------------------------------------------------------*
       1100-READ-BATCH-CONTROL.
           EXEC SQL
               SELECT LAST_REC_NO, JOB_STATUS
                 INTO :H-LAST-REC-NO, :H-JOB-STATUS
                 FROM BATCH_CONTROL
                WHERE JOB_NAME = :H-JOB-NAME
                  AND RUN_DATE = CAST(:H-RUN-DATE AS DATE)
           END-EXEC
           EVALUATE TRUE
               WHEN SQLCODE = 100
                   MOVE ZERO TO H-LAST-REC-NO
                   EXEC SQL
                       INSERT INTO BATCH_CONTROL
                       VALUES (:H-JOB-NAME, CAST(:H-RUN-DATE AS DATE),
                               0, 'R')
                   END-EXEC
                   MOVE 'INSERT BATCH_CONTROL' TO WS-SQL-WHAT
                   PERFORM 8900-CHECK-SQL
                   PERFORM 8000-COMMIT
               WHEN SQLCODE = 0 AND H-JOB-STATUS = 'C'
                   DISPLAY 'LNPOST    RUN ' H-RUN-DATE
                           ' ALREADY COMPLETE - NOTHING TO DO'
                   EXEC SQL DISCONNECT ALL END-EXEC
                   MOVE 4 TO RETURN-CODE
                   STOP RUN
               WHEN SQLCODE = 0
                   DISPLAY 'LNPOST    RESTART AFTER RECORD '
                           H-LAST-REC-NO
               WHEN OTHER
                   MOVE 'SELECT BATCH_CONTROL' TO WS-SQL-WHAT
                   PERFORM 8900-CHECK-SQL
           END-EVALUATE.

       2000-PROCESS.
           READ PAY-IN
               AT END
                   SET WS-EOF TO TRUE
               NOT AT END
                   ADD 1 TO WS-READ
                   MOVE WS-READ TO H-REC-NO
                   IF H-REC-NO <= H-LAST-REC-NO
                       ADD 1 TO WS-SKIPPED
                   ELSE
                       PERFORM 2100-PROCESS-PAYMENT
                       PERFORM 2900-COMMIT-POINT
                   END-IF
           END-READ.

       2100-PROCESS-PAYMENT.
           MOVE SPACES       TO H-REJ-CODE H-REJ-MSG
           MOVE PAY-REF      TO H-PAY-REF
           MOVE PAY-LOAN-ID  TO H-LOAN-ID
           MOVE PAY-DATE     TO H-PAID-DATE
           PERFORM 2200-VALIDATE-INPUT
           IF H-REJ-CODE = SPACES
               PERFORM 2300-CHECK-LOAN
           END-IF
           IF H-REJ-CODE = SPACES
               PERFORM 2400-CHECK-DUPLICATE
           END-IF
           IF H-REJ-CODE = SPACES
               PERFORM 2500-FIND-INSTALMENT
           END-IF
           IF H-REJ-CODE = SPACES
               PERFORM 2600-POST
           ELSE
               PERFORM 2800-REJECT
           END-IF.

       2200-VALIDATE-INPUT.
           MOVE ZERO TO WS-DATE-NUM
           IF PAY-YYYY IS NUMERIC AND PAY-MM IS NUMERIC
              AND PAY-DD IS NUMERIC
               STRING PAY-YYYY PAY-MM PAY-DD DELIMITED BY SIZE
                   INTO WS-DATE-NUM
           END-IF
           EVALUATE TRUE
               WHEN PAY-AMOUNT IS NOT NUMERIC OR PAY-AMOUNT = ZERO
                   MOVE 'E004' TO H-REJ-CODE
                   MOVE 'AMOUNT MISSING OR ZERO' TO H-REJ-MSG
               WHEN FUNCTION TEST-DATE-YYYYMMDD(WS-DATE-NUM) NOT = 0
                   MOVE 'E006' TO H-REJ-CODE
                   MOVE 'INVALID PAYMENT DATE' TO H-REJ-MSG
               WHEN OTHER
                   MOVE PAY-AMOUNT TO H-AMOUNT
           END-EVALUATE.

       2300-CHECK-LOAN.
           EXEC SQL
               SELECT LOAN_STATUS, BALANCE
                 INTO :H-LOAN-STATUS, :H-BALANCE
                 FROM LOAN
                WHERE LOAN_ID = :H-LOAN-ID
           END-EXEC
           EVALUATE TRUE
               WHEN SQLCODE = 100
                   MOVE 'E001' TO H-REJ-CODE
                   MOVE 'LOAN NOT FOUND' TO H-REJ-MSG
               WHEN SQLCODE NOT = 0
                   MOVE 'SELECT LOAN' TO WS-SQL-WHAT
                   PERFORM 8900-CHECK-SQL
               WHEN H-LOAN-STATUS = 'C'
                   MOVE 'E002' TO H-REJ-CODE
                   MOVE 'LOAN IS CLOSED' TO H-REJ-MSG
               WHEN H-AMOUNT > H-BALANCE
                   MOVE 'E008' TO H-REJ-CODE
                   MOVE 'PAYMENT EXCEEDS LOAN BALANCE' TO H-REJ-MSG
           END-EVALUATE.

      *    CHECKED WITH A SELECT, NOT BY CATCHING THE DUPLICATE-KEY
      *    ERROR: ON POSTGRESQL A FAILED STATEMENT ABORTS THE WHOLE
      *    UNIT OF WORK (DB2 WOULD JUST RETURN SQLCODE -803).
       2400-CHECK-DUPLICATE.
           EXEC SQL
               SELECT COUNT(*) INTO :H-COUNT
                 FROM PAYMENT_LOG
                WHERE PAY_REF = :H-PAY-REF
           END-EXEC
           MOVE 'SELECT PAYMENT_LOG' TO WS-SQL-WHAT
           PERFORM 8900-CHECK-SQL
           IF H-COUNT > ZERO
               MOVE 'E005' TO H-REJ-CODE
               MOVE 'PAYMENT REFERENCE ALREADY POSTED' TO H-REJ-MSG
           END-IF.

       2500-FIND-INSTALMENT.
           EXEC SQL
               SELECT INST_NO, AMOUNT_DUE
                 INTO :H-INST-NO, :H-AMOUNT-DUE
                 FROM INSTALMENT
                WHERE LOAN_ID = :H-LOAN-ID
                  AND INST_STATUS IN ('P', 'L')
                ORDER BY DUE_DATE
                FETCH FIRST 1 ROW ONLY
           END-EXEC
           EVALUATE TRUE
               WHEN SQLCODE = 100
                   MOVE 'E007' TO H-REJ-CODE
                   MOVE 'NO OPEN INSTALMENT ON THIS LOAN' TO H-REJ-MSG
               WHEN SQLCODE NOT = 0
                   MOVE 'SELECT INSTALMENT' TO WS-SQL-WHAT
                   PERFORM 8900-CHECK-SQL
               WHEN H-AMOUNT NOT = H-AMOUNT-DUE
                   MOVE 'E003' TO H-REJ-CODE
                   MOVE 'AMOUNT DOES NOT MATCH INSTALMENT'
                     TO H-REJ-MSG
           END-EVALUATE.

       2600-POST.
           EXEC SQL
               UPDATE INSTALMENT
                  SET INST_STATUS = 'Y',
                      PAID_DATE   = CAST(:H-PAID-DATE AS DATE),
                      PAY_REF     = :H-PAY-REF
                WHERE LOAN_ID = :H-LOAN-ID
                  AND INST_NO = :H-INST-NO
           END-EXEC
           MOVE 'UPDATE INSTALMENT' TO WS-SQL-WHAT
           PERFORM 8900-CHECK-SQL
           EXEC SQL
               UPDATE LOAN
                  SET BALANCE = BALANCE - :H-AMOUNT
                WHERE LOAN_ID = :H-LOAN-ID
           END-EXEC
           MOVE 'UPDATE LOAN' TO WS-SQL-WHAT
           PERFORM 8900-CHECK-SQL
           EXEC SQL
               INSERT INTO PAYMENT_LOG
               VALUES (:H-PAY-REF, CAST(:H-RUN-DATE AS DATE),
                       :H-LOAN-ID, :H-INST-NO,
                       CAST(:H-PAID-DATE AS DATE), :H-AMOUNT)
           END-EXEC
           MOVE 'INSERT PAYMENT_LOG' TO WS-SQL-WHAT
           PERFORM 8900-CHECK-SQL
           ADD 1 TO WS-POSTED.

       2800-REJECT.
           EXEC SQL
               INSERT INTO PAYMENT_REJECT
               VALUES (CAST(:H-RUN-DATE AS DATE), :H-REC-NO,
                       :H-PAY-REF, :H-LOAN-ID, :H-REJ-CODE, :H-REJ-MSG)
           END-EXEC
           MOVE 'INSERT PAYMENT_REJECT' TO WS-SQL-WHAT
           PERFORM 8900-CHECK-SQL
           ADD 1 TO WS-REJECTED.

      *----------------------------------------------------------------*
      * COMMIT POINT. THE TEST HOOK FAILS *BEFORE* THE COMMIT, SO THE  *
      * WORK SINCE THE LAST COMMIT IS ROLLED BACK, AS IN A REAL ABEND. *
      *----------------------------------------------------------------*
       2900-COMMIT-POINT.
           IF WS-ABEND-AFTER > ZERO AND H-REC-NO = WS-ABEND-AFTER
               DISPLAY 'LNPOST    *** SIMULATED ABEND AT RECORD '
                       H-REC-NO ' - ROLLING BACK ***'
               EXEC SQL ROLLBACK END-EXEC
               EXEC SQL DISCONNECT ALL END-EXEC
               MOVE 12 TO RETURN-CODE
               STOP RUN
           END-IF
           ADD 1 TO WS-SINCE-COMMIT
           IF WS-SINCE-COMMIT >= WS-COMMIT-EVERY
               PERFORM 8100-SAVE-POSITION
               PERFORM 8000-COMMIT
           END-IF.

       8000-COMMIT.
           EXEC SQL COMMIT END-EXEC
           MOVE 'COMMIT' TO WS-SQL-WHAT
           PERFORM 8900-CHECK-SQL
           MOVE ZERO TO WS-SINCE-COMMIT.

       8100-SAVE-POSITION.
           EXEC SQL
               UPDATE BATCH_CONTROL
                  SET LAST_REC_NO = :H-REC-NO
                WHERE JOB_NAME = :H-JOB-NAME
                  AND RUN_DATE = CAST(:H-RUN-DATE AS DATE)
           END-EXEC
           MOVE 'UPDATE BATCH_CONTROL' TO WS-SQL-WHAT
           PERFORM 8900-CHECK-SQL.

       8900-CHECK-SQL.
           IF SQLCODE NOT = 0
               MOVE SQLCODE TO WS-SQLCODE-D
               DISPLAY 'LNPOST    *** SQL ERROR *** ' WS-SQL-WHAT
                       ' SQLCODE ' WS-SQLCODE-D ' SQLSTATE ' SQLSTATE
               DISPLAY 'LNPOST    ' SQLERRMC
               PERFORM 9900-ABORT
           END-IF.

       9000-TERMINATE.
           CLOSE PAY-IN
           MOVE WS-READ TO H-REC-NO
           EXEC SQL
               UPDATE BATCH_CONTROL
                  SET LAST_REC_NO = :H-REC-NO, JOB_STATUS = 'C'
                WHERE JOB_NAME = :H-JOB-NAME
                  AND RUN_DATE = CAST(:H-RUN-DATE AS DATE)
           END-EXEC
           MOVE 'COMPLETE BATCH_CONTROL' TO WS-SQL-WHAT
           PERFORM 8900-CHECK-SQL
           PERFORM 8000-COMMIT
           EXEC SQL DISCONNECT ALL END-EXEC
           DISPLAY 'LNPOST    RECORDS READ      : ' WS-READ
           DISPLAY 'LNPOST    SKIPPED (RESTART) : ' WS-SKIPPED
           DISPLAY 'LNPOST    POSTED            : ' WS-POSTED
           DISPLAY 'LNPOST    REJECTED          : ' WS-REJECTED
           IF WS-REJECTED > ZERO
               MOVE 4 TO RETURN-CODE
           ELSE
               MOVE 0 TO RETURN-CODE
           END-IF.

       9900-ABORT.
           EXEC SQL ROLLBACK END-EXEC
           EXEC SQL DISCONNECT ALL END-EXEC
           MOVE 16 TO RETURN-CODE
           STOP RUN.
