      *================================================================*
      * PAYREC  - INCOMING PAYMENT FROM THE BANK FILE      LRECL = 39  *
      *================================================================*
       01  PAY-RECORD.
           05  PAY-REF             PIC X(08).
           05  PAY-LOAN-ID         PIC X(10).
           05  PAY-DATE            PIC X(10).
           05  PAY-DATE-R          REDEFINES PAY-DATE.
               10  PAY-YYYY        PIC X(04).
               10  FILLER          PIC X(01).
               10  PAY-MM          PIC X(02).
               10  FILLER          PIC X(01).
               10  PAY-DD          PIC X(02).
           05  PAY-AMOUNT          PIC 9(09)V99.
