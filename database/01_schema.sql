-- =============================================================
-- Library Management System
-- 01_schema.sql : database, tables, constraints and indexes
-- Target: MySQL 8.0.16+ (CHECK constraints, expression defaults)
--
-- WARNING: this script DROPS and recreates the database.
--
-- CONTENTS (tables)
--   setting      library-wide key/value config (library_name,
--                loan_period_days, max_open_loans,
--                block_overdue_borrowers)
--   author       a person who wrote one or more books
--   book         one title / edition in the catalogue (unique ISBN)
--   book_author  many-to-many link book <-> author, with byline order
--   book_copy    one physical copy (unique barcode; status
--                Available / On Loan / Lost / Damaged)
--   borrower     a registered library member (unique email)
--   loan         one copy lent to one borrower; at most one open
--                loan per copy; records which staff account lent
--                and closed it, and whether it was Returned or Lost
--   return_log   audit row per closed loan (written by triggers only)
--
-- Backend note: do not INSERT/UPDATE/DELETE these tables directly
-- from Python; call the procedures in 02_procedures.sql instead.
-- =============================================================

DROP DATABASE IF EXISTS library_db;
CREATE DATABASE library_db
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_0900_ai_ci;
USE library_db;

-- -------------------------------------------------------------
-- SETTING: library-wide configuration (key/value)
-- Keeps library-specific values out of the code, so another
-- single-branch library can reuse the system.
-- -------------------------------------------------------------
CREATE TABLE setting (
    setting_key    VARCHAR(50)  NOT NULL,
    setting_value  VARCHAR(255) NOT NULL,
    CONSTRAINT pk_setting PRIMARY KEY (setting_key)
) ENGINE = InnoDB;

INSERT INTO setting (setting_key, setting_value) VALUES
    ('library_name',     'VinUni Library'),
    ('loan_period_days', '14'),
    ('max_open_loans',   '5'),
    -- '1' = a borrower with an overdue loan cannot borrow more.
    ('block_overdue_borrowers', '1');

-- -------------------------------------------------------------
-- AUTHOR
-- -------------------------------------------------------------
CREATE TABLE author (
    author_id  INT          NOT NULL AUTO_INCREMENT,
    full_name  VARCHAR(255) NOT NULL,
    CONSTRAINT pk_author PRIMARY KEY (author_id),
    -- Not UNIQUE: two different authors can share a name.
    INDEX idx_author_name (full_name)
) ENGINE = InnoDB;

-- -------------------------------------------------------------
-- BOOK: one title / edition in the catalogue
-- -------------------------------------------------------------
CREATE TABLE book (
    book_id           INT          NOT NULL AUTO_INCREMENT,
    isbn              VARCHAR(13)  NOT NULL,
    title             VARCHAR(500) NOT NULL,
    publication_year  INT          NULL,
    CONSTRAINT pk_book PRIMARY KEY (book_id),
    CONSTRAINT uq_book_isbn UNIQUE (isbn),
    CONSTRAINT chk_book_isbn_length CHECK (CHAR_LENGTH(isbn) IN (10, 13)),
    CONSTRAINT chk_book_year CHECK (publication_year IS NULL OR publication_year BETWEEN 0 AND 2100),
    INDEX idx_book_title (title)
) ENGINE = InnoDB;

-- -------------------------------------------------------------
-- BOOK_AUTHOR: resolves the many-to-many Book <-> Author link
-- -------------------------------------------------------------
CREATE TABLE book_author (
    book_id       INT              NOT NULL,
    author_id     INT              NOT NULL,
    author_order  TINYINT UNSIGNED NOT NULL DEFAULT 1,
    CONSTRAINT pk_book_author PRIMARY KEY (book_id, author_id),
    -- Each position in a book's byline is used once.
    CONSTRAINT uq_book_author_order UNIQUE (book_id, author_order),
    CONSTRAINT chk_book_author_order CHECK (author_order >= 1),
    CONSTRAINT fk_book_author_book
        FOREIGN KEY (book_id) REFERENCES book (book_id)
        ON DELETE CASCADE,
    CONSTRAINT fk_book_author_author
        FOREIGN KEY (author_id) REFERENCES author (author_id)
        ON DELETE RESTRICT,
    INDEX idx_book_author_author (author_id)
) ENGINE = InnoDB;

-- -------------------------------------------------------------
-- BOOK_COPY: one physical copy that can be lent out
-- -------------------------------------------------------------
CREATE TABLE book_copy (
    copy_id        INT         NOT NULL AUTO_INCREMENT,
    book_id        INT         NOT NULL,
    barcode        VARCHAR(20) NOT NULL,
    -- Only 'Available' copies can be lent. 'Damaged' copies wait for
    -- repair or withdrawal.
    status         ENUM('Available', 'On Loan', 'Lost', 'Damaged') NOT NULL DEFAULT 'Available',
    acquired_date  DATE        NOT NULL DEFAULT (CURRENT_DATE),
    CONSTRAINT pk_book_copy PRIMARY KEY (copy_id),
    CONSTRAINT uq_book_copy_barcode UNIQUE (barcode),
    -- A book with copies cannot be deleted.
    CONSTRAINT fk_book_copy_book
        FOREIGN KEY (book_id) REFERENCES book (book_id)
        ON DELETE RESTRICT,
    INDEX idx_book_copy_book_status (book_id, status)
) ENGINE = InnoDB;

-- -------------------------------------------------------------
-- BORROWER: a registered library member
-- -------------------------------------------------------------
CREATE TABLE borrower (
    borrower_id  INT          NOT NULL AUTO_INCREMENT,
    full_name    VARCHAR(100) NOT NULL,
    email        VARCHAR(255) NOT NULL,
    phone        VARCHAR(20)  NULL,
    join_date    DATE         NOT NULL DEFAULT (CURRENT_DATE),
    is_active    BOOLEAN      NOT NULL DEFAULT TRUE,
    CONSTRAINT pk_borrower PRIMARY KEY (borrower_id),
    CONSTRAINT uq_borrower_email UNIQUE (email),
    CONSTRAINT chk_borrower_email CHECK (email LIKE '%_@_%._%'),
    INDEX idx_borrower_name (full_name)
) ENGINE = InnoDB;

-- -------------------------------------------------------------
-- LOAN: one copy lent to one borrower
-- -------------------------------------------------------------
CREATE TABLE loan (
    loan_id      INT  NOT NULL AUTO_INCREMENT,
    copy_id      INT  NOT NULL,
    borrower_id  INT  NOT NULL,
    loan_date    DATE NOT NULL,
    due_date     DATE NOT NULL,
    return_date  DATE NULL,                     -- date the loan was closed; NULL while open
    -- How the loan was closed: the copy came back, or it was reported lost.
    closed_as    ENUM('Returned', 'Lost') NULL,
    -- Staff MySQL account that lent / closed the loan. Filled by the
    -- loan triggers from USER(), never by the caller.
    checked_out_by  VARCHAR(32) NOT NULL,
    closed_by       VARCHAR(32) NULL,
    -- 1 while the loan is open, NULL once returned.
    -- UNIQUE (copy_id, open_flag) allows many closed loans per copy
    -- (NULLs never collide) but at most ONE open loan per copy.
    open_flag    TINYINT GENERATED ALWAYS AS (IF(return_date IS NULL, 1, NULL)) STORED,
    CONSTRAINT pk_loan PRIMARY KEY (loan_id),
    CONSTRAINT uq_loan_one_open_per_copy UNIQUE (copy_id, open_flag),
    CONSTRAINT chk_loan_due_after_loan CHECK (due_date >= loan_date),
    CONSTRAINT chk_loan_return_after_loan CHECK (return_date IS NULL OR return_date >= loan_date),
    CONSTRAINT chk_loan_closed CHECK (
        (return_date IS NULL AND closed_as IS NULL AND closed_by IS NULL)
        OR (return_date IS NOT NULL AND closed_as IS NOT NULL AND closed_by IS NOT NULL)),
    CONSTRAINT fk_loan_copy
        FOREIGN KEY (copy_id) REFERENCES book_copy (copy_id)
        ON DELETE RESTRICT,
    CONSTRAINT fk_loan_borrower
        FOREIGN KEY (borrower_id) REFERENCES borrower (borrower_id)
        ON DELETE RESTRICT,
    INDEX idx_loan_borrower_return (borrower_id, return_date),  -- open loans per borrower
    INDEX idx_loan_return_due (return_date, due_date),          -- overdue list
    INDEX idx_loan_loan_date (loan_date)                        -- activity reports
) ENGINE = InnoDB;

-- -------------------------------------------------------------
-- RETURN_LOG: audit trail of closed loans, written only by triggers
-- -------------------------------------------------------------
CREATE TABLE return_log (
    log_id       INT      NOT NULL AUTO_INCREMENT,
    loan_id      INT      NOT NULL,
    returned_at  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    days_late    INT      NOT NULL DEFAULT 0,
    outcome      ENUM('Returned', 'Lost') NOT NULL DEFAULT 'Returned',
    processed_by VARCHAR(32) NOT NULL,          -- staff account that closed the loan
    CONSTRAINT pk_return_log PRIMARY KEY (log_id),
    CONSTRAINT uq_return_log_loan UNIQUE (loan_id),             -- at most one log row per loan
    CONSTRAINT chk_return_log_days_late CHECK (days_late >= 0),
    CONSTRAINT fk_return_log_loan
        FOREIGN KEY (loan_id) REFERENCES loan (loan_id)
        ON DELETE RESTRICT
) ENGINE = InnoDB;
