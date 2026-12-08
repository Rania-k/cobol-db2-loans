-- =====================================================================
-- 01_ddl.sql - loan servicing schema (3NF)
-- Written in SQL that DB2 for z/OS and PostgreSQL both accept, except
-- where noted. Runs on PostgreSQL in this repository.
-- =====================================================================
DROP TABLE IF EXISTS BATCH_CONTROL;
DROP TABLE IF EXISTS PAYMENT_REJECT;
DROP TABLE IF EXISTS PAYMENT_LOG;
DROP TABLE IF EXISTS INSTALMENT;
DROP TABLE IF EXISTS LOAN;
DROP TABLE IF EXISTS CUSTOMER;

CREATE TABLE CUSTOMER (
    CUST_ID      CHAR(8)       NOT NULL,
    CUST_NAME    VARCHAR(40)   NOT NULL,
    COUNTRY      CHAR(2)       NOT NULL,
    RISK_GRADE   CHAR(1)       NOT NULL,
    CONSTRAINT PK_CUSTOMER PRIMARY KEY (CUST_ID),
    CONSTRAINT CK_CUST_GRADE CHECK (RISK_GRADE IN ('A','B','C','D','E'))
);

CREATE TABLE LOAN (
    LOAN_ID      CHAR(10)      NOT NULL,
    CUST_ID      CHAR(8)       NOT NULL,
    PRODUCT      CHAR(3)       NOT NULL,
    PRINCIPAL    DECIMAL(13,2) NOT NULL,
    RATE         DECIMAL(5,4)  NOT NULL,
    START_DATE   DATE          NOT NULL,
    BALANCE      DECIMAL(13,2) NOT NULL,
    LOAN_STATUS  CHAR(1)       NOT NULL,
    CONSTRAINT PK_LOAN PRIMARY KEY (LOAN_ID),
    CONSTRAINT FK_LOAN_CUST FOREIGN KEY (CUST_ID) REFERENCES CUSTOMER,
    CONSTRAINT CK_LOAN_PRODUCT CHECK (PRODUCT IN ('MTG','CAR','PER')),
    CONSTRAINT CK_LOAN_STATUS CHECK (LOAN_STATUS IN ('A','C','D')),
    CONSTRAINT CK_LOAN_BAL CHECK (BALANCE >= 0)
);
CREATE INDEX IX_LOAN_CUST ON LOAN (CUST_ID);

-- one row per scheduled monthly instalment
CREATE TABLE INSTALMENT (
    LOAN_ID      CHAR(10)      NOT NULL,
    INST_NO      SMALLINT      NOT NULL,
    DUE_DATE     DATE          NOT NULL,
    AMOUNT_DUE   DECIMAL(11,2) NOT NULL,
    INST_STATUS  CHAR(1)       NOT NULL,   -- P pending, Y paid, L late
    PAID_DATE    DATE,
    PAY_REF      CHAR(8),
    CONSTRAINT PK_INSTALMENT PRIMARY KEY (LOAN_ID, INST_NO),
    CONSTRAINT FK_INST_LOAN FOREIGN KEY (LOAN_ID) REFERENCES LOAN,
    CONSTRAINT CK_INST_STATUS CHECK (INST_STATUS IN ('P','Y','L'))
);
-- supports "oldest unpaid instalment of a loan" and the arrears query
-- (see docs/PERFORMANCE.md for the measurement that justified it)
CREATE INDEX IX_INST_OPEN ON INSTALMENT (LOAN_ID, INST_STATUS, DUE_DATE);

-- one row per accepted payment; PAY_REF is unique, so the same bank
-- reference can never be posted twice
CREATE TABLE PAYMENT_LOG (
    PAY_REF      CHAR(8)       NOT NULL,
    RUN_DATE     DATE          NOT NULL,
    LOAN_ID      CHAR(10)      NOT NULL,
    INST_NO      SMALLINT      NOT NULL,
    PAID_DATE    DATE          NOT NULL,
    AMOUNT       DECIMAL(11,2) NOT NULL,
    CONSTRAINT PK_PAYMENT_LOG PRIMARY KEY (PAY_REF),
    CONSTRAINT FK_PLOG_INST FOREIGN KEY (LOAN_ID, INST_NO)
        REFERENCES INSTALMENT
);

-- rejected input records; written in the same unit of work as the
-- postings, so a restart never loses or duplicates a reject
CREATE TABLE PAYMENT_REJECT (
    RUN_DATE     DATE          NOT NULL,
    REC_NO       INTEGER       NOT NULL,
    PAY_REF      CHAR(8)       NOT NULL,
    LOAN_ID      CHAR(10)      NOT NULL,
    REJ_CODE     CHAR(4)       NOT NULL,
    REJ_MSG      VARCHAR(40)   NOT NULL,
    CONSTRAINT PK_PAYMENT_REJECT PRIMARY KEY (RUN_DATE, REC_NO)
);

-- restart information, updated in the same unit of work as the data
CREATE TABLE BATCH_CONTROL (
    JOB_NAME     CHAR(8)       NOT NULL,
    RUN_DATE     DATE          NOT NULL,
    LAST_REC_NO  INTEGER       NOT NULL,
    JOB_STATUS   CHAR(1)       NOT NULL,   -- R running, C complete
    CONSTRAINT PK_BATCH_CONTROL PRIMARY KEY (JOB_NAME, RUN_DATE)
);
