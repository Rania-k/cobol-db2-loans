       IDENTIFICATION DIVISION.
       PROGRAM-ID. LNARREAR.
      *================================================================*
      * LNARREAR - END-OF-DAY ARREARS PROCESSING AND REPORT            *
      *                                                                *
      * STEP 1 (UPDATE, ONE UNIT OF WORK)                              *
      *   - OPEN INSTALMENTS DUE BEFORE THE RUN DATE BECOME LATE ('L') *
      *   - A LOAN WITH AN INSTALMENT MORE THAN 90 DAYS LATE IS        *
      *     FLAGGED AS DEFAULTED ('D')                                 *
      * STEP 2 (REPORT, READ ONLY)                                     *
      *   - ARREARS BY PRODUCT AND CUSTOMER RISK GRADE, WITH DAYS-     *
      *     PAST-DUE BUCKETS, FROM ONE JOIN/GROUP BY CURSOR            *
      *   - REJECTED PAYMENTS OF THE RUN                               *
      *   - RECONCILIATION: RECORDS IN = POSTED + REJECTED             *
      *                                                                *
      * ENV    : RUN_DATE (YYYY-MM-DD), DB_NAME, DB_USER, DB_PASS      *
      * OUTPUT : ARRRPT - 100-COLUMN REPORT                            *
      * RC     : 0 OK, 8 OUT OF BALANCE, 16 SQL OR FILE ERROR          *
      *================================================================*
       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT RPT-OUT ASSIGN TO ARRRPT
                          ORGANIZATION IS LINE SEQUENTIAL
                          FILE STATUS  IS WS-FS.
       DATA DIVISION.
       FILE SECTION.
       FD  RPT-OUT.
       01  RPT-LINE                PIC X(100).

       WORKING-STORAGE SECTION.
       01  WS-FS                   PIC X(02).
       01  WS-SQL-WHAT             PIC X(30).
       01  WS-SQLCODE-D            PIC -9(9).
       01  WS-LATE-ROWS            PIC 9(07) VALUE ZERO.
       01  WS-DEFAULT-ROWS         PIC 9(07) VALUE ZERO.
       01  WS-TOTALS.
           05  WS-T-LOANS          PIC 9(07)      VALUE ZERO.
           05  WS-T-BALANCE        PIC 9(13)V99   VALUE ZERO.
           05  WS-T-B1             PIC 9(11)V99   VALUE ZERO.
           05  WS-T-B2             PIC 9(11)V99   VALUE ZERO.
           05  WS-T-B3             PIC 9(11)V99   VALUE ZERO.
           05  WS-T-B4             PIC 9(11)V99   VALUE ZERO.
       01  WS-CHECK                PIC S9(09).

           EXEC SQL INCLUDE SQLCA END-EXEC.

           EXEC SQL BEGIN DECLARE SECTION END-EXEC.
       01  DB-NAME                 PIC X(40).
       01  DB-USER                 PIC X(20).
       01  DB-PASS                 PIC X(20).
       01  H-RUN-DATE              PIC X(10).
       01  H-PRODUCT               PIC X(03).
       01  H-GRADE                 PIC X(01).
       01  H-LOANS                 PIC S9(09).
       01  H-BALANCE               PIC S9(13)V99.
       01  H-B1                    PIC S9(11)V99.
       01  H-B2                    PIC S9(11)V99.
       01  H-B3                    PIC S9(11)V99.
       01  H-B4                    PIC S9(11)V99.
       01  H-REC-NO                PIC S9(09).
       01  H-PAY-REF               PIC X(08).
       01  H-LOAN-ID               PIC X(10).
       01  H-REJ-CODE              PIC X(04).
       01  H-REJ-MSG               PIC X(40).
       01  H-IN-COUNT              PIC S9(09).
       01  H-POSTED                PIC S9(09).
       01  H-POSTED-AMT            PIC S9(11)V99.
       01  H-REJECTED              PIC S9(09).
           EXEC SQL END DECLARE SECTION END-EXEC.

      *---------------------------- REPORT LINES ----------------------*
       01  HDR-1.
           05  FILLER              PIC X(40)
                   VALUE 'LOAN ARREARS REPORT'.
           05  FILLER              PIC X(10) VALUE 'RUN DATE: '.
           05  HDR-DATE            PIC X(10).
       01  HDR-2.
           05  FILLER              PIC X(50) VALUE
               'PRODUCT GRADE  LOANS   OUTSTANDING BALANCE'.
           05  FILLER              PIC X(50) VALUE
               '      1-30 DAYS     31-60     61-90  OVER 90'.
       01  DASH-LINE               PIC X(100) VALUE ALL '-'.
       01  ARR-LINE.
           05  FILLER              PIC X(02) VALUE SPACES.
           05  AL-PRODUCT          PIC X(03).
           05  FILLER              PIC X(05) VALUE SPACES.
           05  AL-GRADE            PIC X(01).
           05  AL-LOANS            PIC ZZZ,ZZ9.
           05  AL-BALANCE          PIC ZZ,ZZZ,ZZZ,ZZZ,ZZ9.99.
           05  AL-B1               PIC ZZZ,ZZZ,ZZ9.99.
           05  AL-B2               PIC ZZZ,ZZ9.99.
           05  AL-B3               PIC ZZZ,ZZ9.99.
           05  AL-B4               PIC ZZZ,ZZ9.99.
       01  REJ-LINE.
           05  FILLER              PIC X(02) VALUE SPACES.
           05  RL-REC-NO           PIC ZZZ9.
           05  FILLER              PIC X(02) VALUE SPACES.
           05  RL-PAY-REF          PIC X(08).
           05  FILLER              PIC X(02) VALUE SPACES.
           05  RL-LOAN-ID          PIC X(10).
           05  FILLER              PIC X(02) VALUE SPACES.
           05  RL-CODE             PIC X(04).
           05  FILLER              PIC X(02) VALUE SPACES.
           05  RL-MSG              PIC X(40).
       01  CNT-LINE.
           05  FILLER              PIC X(02) VALUE SPACES.
           05  CNT-LABEL           PIC X(36).
           05  CNT-VALUE           PIC Z,ZZZ,ZZ9.
           05  FILLER              PIC X(03) VALUE SPACES.
           05  CNT-AMOUNT          PIC Z,ZZZ,ZZZ,ZZ9.99 BLANK WHEN ZERO.
       01  MSG-LINE                PIC X(100).

       PROCEDURE DIVISION.
       0000-MAIN.
           PERFORM 1000-INITIALISE
           PERFORM 2000-UPDATE-ARREARS
           PERFORM 3000-ARREARS-SECTION
           PERFORM 4000-REJECT-SECTION
           PERFORM 5000-CONTROL-SECTION
           CLOSE RPT-OUT
           EXEC SQL DISCONNECT ALL END-EXEC
           STOP RUN.

       1000-INITIALISE.
           ACCEPT H-RUN-DATE FROM ENVIRONMENT 'RUN_DATE'
           ACCEPT DB-NAME    FROM ENVIRONMENT 'DB_NAME'
           ACCEPT DB-USER    FROM ENVIRONMENT 'DB_USER'
           ACCEPT DB-PASS    FROM ENVIRONMENT 'DB_PASS'
           EXEC SQL
               CONNECT :DB-USER IDENTIFIED BY :DB-PASS USING :DB-NAME
           END-EXEC
           MOVE 'CONNECT' TO WS-SQL-WHAT
           PERFORM 8900-CHECK-SQL
           OPEN OUTPUT RPT-OUT
           IF WS-FS NOT = '00'
               DISPLAY 'LNARREAR  *** ABORT *** CANNOT OPEN ARRRPT'
               PERFORM 9900-ABORT
           END-IF
           MOVE H-RUN-DATE TO HDR-DATE
           WRITE RPT-LINE FROM HDR-1
           WRITE RPT-LINE FROM DASH-LINE.

      *----------------------------------------------------------------*
      * DB2 WOULD WRITE THE 90-DAY TEST AS  DUE_DATE < :RUN - 90 DAYS  *
      *----------------------------------------------------------------*
       2000-UPDATE-ARREARS.
           EXEC SQL
               UPDATE INSTALMENT
                  SET INST_STATUS = 'L'
                WHERE INST_STATUS = 'P'
                  AND DUE_DATE < CAST(:H-RUN-DATE AS DATE)
           END-EXEC
           IF SQLCODE NOT = 100
               MOVE 'UPDATE INSTALMENT LATE' TO WS-SQL-WHAT
               PERFORM 8900-CHECK-SQL
               MOVE SQLERRD(3) TO WS-LATE-ROWS
           END-IF
           EXEC SQL
               UPDATE LOAN
                  SET LOAN_STATUS = 'D'
                WHERE LOAN_STATUS = 'A'
                  AND LOAN_ID IN
                      (SELECT LOAN_ID FROM INSTALMENT
                        WHERE INST_STATUS = 'L'
                          AND DUE_DATE <
                              CAST(:H-RUN-DATE AS DATE) - 90)
           END-EXEC
           IF SQLCODE NOT = 100
               MOVE 'UPDATE LOAN DEFAULT' TO WS-SQL-WHAT
               PERFORM 8900-CHECK-SQL
               MOVE SQLERRD(3) TO WS-DEFAULT-ROWS
           END-IF
           EXEC SQL COMMIT END-EXEC
           MOVE 'COMMIT' TO WS-SQL-WHAT
           PERFORM 8900-CHECK-SQL
           DISPLAY 'LNARREAR  INSTALMENTS MARKED LATE : ' WS-LATE-ROWS
           DISPLAY 'LNARREAR  LOANS FLAGGED DEFAULTED : '
                   WS-DEFAULT-ROWS.

      *----------------------------------------------------------------*
      * ONE CURSOR: OPEN LOANS JOINED TO CUSTOMER, LEFT JOINED TO A    *
      * DERIVED TABLE OF OVERDUE AMOUNTS PER LOAN BY DAYS PAST DUE.    *
      *----------------------------------------------------------------*
       3000-ARREARS-SECTION.
           MOVE 'ARREARS BY PRODUCT AND RISK GRADE (OPEN AND DEFAULTED'
             TO MSG-LINE
           MOVE ' LOANS)' TO MSG-LINE(55:)
           WRITE RPT-LINE FROM MSG-LINE
           WRITE RPT-LINE FROM HDR-2
           WRITE RPT-LINE FROM DASH-LINE
           EXEC SQL
               DECLARE ARR_CUR CURSOR FOR
               SELECT L.PRODUCT, C.RISK_GRADE, COUNT(*),
                      SUM(L.BALANCE),
                      SUM(COALESCE(O.B1, 0)), SUM(COALESCE(O.B2, 0)),
                      SUM(COALESCE(O.B3, 0)), SUM(COALESCE(O.B4, 0))
                 FROM LOAN L
                 JOIN CUSTOMER C ON C.CUST_ID = L.CUST_ID
                 LEFT JOIN
                     (SELECT I.LOAN_ID,
                        SUM(CASE WHEN CAST(:H-RUN-DATE AS DATE)
                                    - I.DUE_DATE BETWEEN 1 AND 30
                            THEN I.AMOUNT_DUE ELSE 0 END) AS B1,
                        SUM(CASE WHEN CAST(:H-RUN-DATE AS DATE)
                                    - I.DUE_DATE BETWEEN 31 AND 60
                            THEN I.AMOUNT_DUE ELSE 0 END) AS B2,
                        SUM(CASE WHEN CAST(:H-RUN-DATE AS DATE)
                                    - I.DUE_DATE BETWEEN 61 AND 90
                            THEN I.AMOUNT_DUE ELSE 0 END) AS B3,
                        SUM(CASE WHEN CAST(:H-RUN-DATE AS DATE)
                                    - I.DUE_DATE > 90
                            THEN I.AMOUNT_DUE ELSE 0 END) AS B4
                        FROM INSTALMENT I
                       WHERE I.INST_STATUS IN ('P', 'L')
                         AND I.DUE_DATE < CAST(:H-RUN-DATE AS DATE)
                       GROUP BY I.LOAN_ID) O
                   ON O.LOAN_ID = L.LOAN_ID
                WHERE L.LOAN_STATUS IN ('A', 'D')
                GROUP BY L.PRODUCT, C.RISK_GRADE
                ORDER BY L.PRODUCT, C.RISK_GRADE
           END-EXEC
           EXEC SQL OPEN ARR_CUR END-EXEC
           MOVE 'OPEN ARR_CUR' TO WS-SQL-WHAT
           PERFORM 8900-CHECK-SQL
           PERFORM UNTIL SQLCODE = 100
               EXEC SQL
                   FETCH ARR_CUR
                    INTO :H-PRODUCT, :H-GRADE, :H-LOANS, :H-BALANCE,
                         :H-B1, :H-B2, :H-B3, :H-B4
               END-EXEC
               IF SQLCODE = 0
                   PERFORM 3100-ARREARS-LINE
               ELSE
                   IF SQLCODE NOT = 100
                       MOVE 'FETCH ARR_CUR' TO WS-SQL-WHAT
                       PERFORM 8900-CHECK-SQL
                   END-IF
               END-IF
           END-PERFORM
           EXEC SQL CLOSE ARR_CUR END-EXEC
           WRITE RPT-LINE FROM DASH-LINE
           MOVE 'TOT' TO AL-PRODUCT
           MOVE SPACE TO AL-GRADE
           MOVE WS-T-LOANS   TO AL-LOANS
           MOVE WS-T-BALANCE TO AL-BALANCE
           MOVE WS-T-B1 TO AL-B1
           MOVE WS-T-B2 TO AL-B2
           MOVE WS-T-B3 TO AL-B3
           MOVE WS-T-B4 TO AL-B4
           WRITE RPT-LINE FROM ARR-LINE.

       3100-ARREARS-LINE.
           MOVE H-PRODUCT TO AL-PRODUCT
           MOVE H-GRADE   TO AL-GRADE
           MOVE H-LOANS   TO AL-LOANS
           MOVE H-BALANCE TO AL-BALANCE
           MOVE H-B1 TO AL-B1
           MOVE H-B2 TO AL-B2
           MOVE H-B3 TO AL-B3
           MOVE H-B4 TO AL-B4
           WRITE RPT-LINE FROM ARR-LINE
           ADD H-LOANS   TO WS-T-LOANS
           ADD H-BALANCE TO WS-T-BALANCE
           ADD H-B1 TO WS-T-B1
           ADD H-B2 TO WS-T-B2
           ADD H-B3 TO WS-T-B3
           ADD H-B4 TO WS-T-B4.

       4000-REJECT-SECTION.
           MOVE SPACES TO RPT-LINE
           WRITE RPT-LINE
           MOVE 'REJECTED PAYMENTS' TO MSG-LINE
           WRITE RPT-LINE FROM MSG-LINE
           MOVE '   REC  PAY REF   LOAN        CODE  REASON'
             TO MSG-LINE
           WRITE RPT-LINE FROM MSG-LINE
           WRITE RPT-LINE FROM DASH-LINE
           EXEC SQL
               DECLARE REJ_CUR CURSOR FOR
               SELECT REC_NO, PAY_REF, LOAN_ID, REJ_CODE, REJ_MSG
                 FROM PAYMENT_REJECT
                WHERE RUN_DATE = CAST(:H-RUN-DATE AS DATE)
                ORDER BY REC_NO
           END-EXEC
           EXEC SQL OPEN REJ_CUR END-EXEC
           MOVE 'OPEN REJ_CUR' TO WS-SQL-WHAT
           PERFORM 8900-CHECK-SQL
           PERFORM UNTIL SQLCODE = 100
               EXEC SQL
                   FETCH REJ_CUR
                    INTO :H-REC-NO, :H-PAY-REF, :H-LOAN-ID,
                         :H-REJ-CODE, :H-REJ-MSG
               END-EXEC
               IF SQLCODE = 0
                   MOVE H-REC-NO   TO RL-REC-NO
                   MOVE H-PAY-REF  TO RL-PAY-REF
                   MOVE H-LOAN-ID  TO RL-LOAN-ID
                   MOVE H-REJ-CODE TO RL-CODE
                   MOVE H-REJ-MSG  TO RL-MSG
                   WRITE RPT-LINE FROM REJ-LINE
               ELSE
                   IF SQLCODE NOT = 100
                       MOVE 'FETCH REJ_CUR' TO WS-SQL-WHAT
                       PERFORM 8900-CHECK-SQL
                   END-IF
               END-IF
           END-PERFORM
           EXEC SQL CLOSE REJ_CUR END-EXEC.

       5000-CONTROL-SECTION.
           MOVE SPACES TO RPT-LINE
           WRITE RPT-LINE
           MOVE 'CONTROL TOTALS' TO MSG-LINE
           WRITE RPT-LINE FROM MSG-LINE
           WRITE RPT-LINE FROM DASH-LINE
           MOVE ZERO TO H-IN-COUNT
           EXEC SQL
               SELECT COALESCE(MAX(LAST_REC_NO), 0) INTO :H-IN-COUNT
                 FROM BATCH_CONTROL
                WHERE JOB_NAME = 'LNPOST'
                  AND RUN_DATE = CAST(:H-RUN-DATE AS DATE)
                  AND JOB_STATUS = 'C'
           END-EXEC
           MOVE 'SELECT BATCH_CONTROL' TO WS-SQL-WHAT
           PERFORM 8900-CHECK-SQL
           EXEC SQL
               SELECT COUNT(*), COALESCE(SUM(AMOUNT), 0)
                 INTO :H-POSTED, :H-POSTED-AMT
                 FROM PAYMENT_LOG
                WHERE RUN_DATE = CAST(:H-RUN-DATE AS DATE)
           END-EXEC
           MOVE 'SELECT PAYMENT_LOG' TO WS-SQL-WHAT
           PERFORM 8900-CHECK-SQL
           EXEC SQL
               SELECT COUNT(*) INTO :H-REJECTED
                 FROM PAYMENT_REJECT
                WHERE RUN_DATE = CAST(:H-RUN-DATE AS DATE)
           END-EXEC
           MOVE 'SELECT PAYMENT_REJECT' TO WS-SQL-WHAT
           PERFORM 8900-CHECK-SQL
           MOVE 'PAYMENT RECORDS IN (LNPOST)' TO CNT-LABEL
           MOVE H-IN-COUNT TO CNT-VALUE
           MOVE ZERO TO CNT-AMOUNT
           WRITE RPT-LINE FROM CNT-LINE
           MOVE 'PAYMENTS POSTED / AMOUNT' TO CNT-LABEL
           MOVE H-POSTED TO CNT-VALUE
           MOVE H-POSTED-AMT TO CNT-AMOUNT
           WRITE RPT-LINE FROM CNT-LINE
           MOVE 'PAYMENTS REJECTED' TO CNT-LABEL
           MOVE H-REJECTED TO CNT-VALUE
           MOVE ZERO TO CNT-AMOUNT
           WRITE RPT-LINE FROM CNT-LINE
           MOVE 'INSTALMENTS MARKED LATE TODAY' TO CNT-LABEL
           MOVE WS-LATE-ROWS TO CNT-VALUE
           WRITE RPT-LINE FROM CNT-LINE
           MOVE 'LOANS FLAGGED DEFAULTED TODAY' TO CNT-LABEL
           MOVE WS-DEFAULT-ROWS TO CNT-VALUE
           WRITE RPT-LINE FROM CNT-LINE
           COMPUTE WS-CHECK = H-POSTED + H-REJECTED
           IF WS-CHECK = H-IN-COUNT
               MOVE 'RECONCILIATION: OK  (IN = POSTED + REJECTED)'
                 TO MSG-LINE
               MOVE 0 TO RETURN-CODE
           ELSE
               MOVE '*** RECONCILIATION FAILED - OUT OF BALANCE ***'
                 TO MSG-LINE
               MOVE 8 TO RETURN-CODE
           END-IF
           WRITE RPT-LINE FROM MSG-LINE
           DISPLAY 'LNARREAR  ' FUNCTION TRIM(MSG-LINE TRAILING).

       8900-CHECK-SQL.
           IF SQLCODE NOT = 0
               MOVE SQLCODE TO WS-SQLCODE-D
               DISPLAY 'LNARREAR  *** SQL ERROR *** ' WS-SQL-WHAT
                       ' SQLCODE ' WS-SQLCODE-D ' SQLSTATE ' SQLSTATE
               DISPLAY 'LNARREAR  ' SQLERRMC
               PERFORM 9900-ABORT
           END-IF.

       9900-ABORT.
           EXEC SQL ROLLBACK END-EXEC
           EXEC SQL DISCONNECT ALL END-EXEC
           MOVE 16 TO RETURN-CODE
           STOP RUN.
