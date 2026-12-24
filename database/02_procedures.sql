-- =============================================================
-- Library Management System
-- 02_procedures.sql : stored procedures
--   Part A - core workflow: checkout and return
--   Part B - standard operations per entity:
--            insert / update / delete / get by id / list by page
--
-- Errors are raised with SQLSTATE '45000' and a readable
-- MESSAGE_TEXT, which the web app can show to the librarian.
-- List procedures return COUNT(*) OVER () AS total_rows on every
-- row, so the app gets the page and the total in one query.
--
-- CONTENTS                                   (L = librarian may call,
--                                             A = admin only)
--   Part A - core workflow
--     sp_checkout_copy(copy_id, borrower_id, OUT loan_id)        L
--     sp_return_copy(copy_id, OUT days_late)                     L
--     sp_report_copy_lost(copy_id)  close open loan as Lost      L
--   Part B - author
--     sp_author_insert(full_name, OUT author_id)                 A
--     sp_author_update(author_id, full_name)                     A
--     sp_author_delete(author_id)                                A
--     sp_author_get_by_id(author_id)                             L
--     sp_author_list_page(page, page_size, search)               L
--   Part B - book
--     sp_book_insert(isbn, title, publication_year, OUT book_id) A
--     sp_book_update(book_id, isbn, title, publication_year)     A
--     sp_book_delete(book_id)                                    A
--     sp_book_add_author(book_id, author_id, author_order)       A
--     sp_book_remove_author(book_id, author_id)                  A
--     sp_book_get_by_id(book_id)                                 L
--     sp_book_list_page(page, page_size, search)                 L
--   Part B - book copy
--     sp_copy_insert(book_id, barcode, acquired_date, OUT copy_id) A
--     sp_copy_update(copy_id, barcode, acquired_date)            A
--     sp_copy_set_status(copy_id, status)
--                        'Available' | 'Lost' | 'Damaged'        L
--     sp_copy_delete(copy_id)                                    A
--     sp_copy_get_by_id(copy_id)                                 L
--     sp_copy_list_page(page, page_size, book_id)                L
--   Part B - borrower
--     sp_borrower_insert(full_name, email, phone, OUT borrower_id) L
--     sp_borrower_update(borrower_id, full_name, email, phone,
--                        is_active)                              L
--     sp_borrower_delete(borrower_id)                            A
--     sp_borrower_get_by_id(borrower_id)                         L
--     sp_borrower_list_page(page, page_size, search)             L
--   Part B - loan (read only; created/closed by Part A)
--     sp_loan_get_by_id(loan_id)                                 L
--     sp_loan_list_page(page, page_size, open_only, borrower_id) L
--
-- Depends on: 01_schema.sql; sp_book_* read vw_book_availability
-- from 04_views.sql at call time.
-- =============================================================

USE library_db;

DELIMITER $$

-- =============================================================
-- PART A: CORE WORKFLOW
-- =============================================================

-- -------------------------------------------------------------
-- sp_checkout_copy: lend one copy to one borrower.
-- Rules: copy exists and is Available; borrower exists, is
-- active, has fewer open loans than max_open_loans, and (when
-- block_overdue_borrowers = '1') has no overdue loan.
-- Runs in its own transaction (it commits any open one first).
-- -------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_checkout_copy $$
CREATE PROCEDURE sp_checkout_copy(
    IN  p_copy_id      INT,
    IN  p_borrower_id  INT,
    OUT p_loan_id      INT
)
BEGIN
    DECLARE v_status      VARCHAR(20) DEFAULT NULL;
    DECLARE v_active      BOOLEAN     DEFAULT NULL;
    DECLARE v_open_loans  INT         DEFAULT 0;
    DECLARE v_max_loans   INT         DEFAULT 5;
    DECLARE v_period      INT         DEFAULT 14;
    DECLARE v_block_late  BOOLEAN     DEFAULT TRUE;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SELECT CAST(setting_value AS UNSIGNED) INTO v_max_loans
      FROM setting WHERE setting_key = 'max_open_loans';
    SELECT CAST(setting_value AS UNSIGNED) INTO v_period
      FROM setting WHERE setting_key = 'loan_period_days';
    SELECT setting_value = '1' INTO v_block_late
      FROM setting WHERE setting_key = 'block_overdue_borrowers';

    START TRANSACTION;

    -- Lock the copy row so two librarians cannot lend it at once.
    SELECT status INTO v_status
      FROM book_copy WHERE copy_id = p_copy_id
       FOR UPDATE;

    IF v_status IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Copy not found';
    END IF;
    IF v_status <> 'Available' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Copy is not available for loan';
    END IF;

    -- Lock the borrower row so the loan-limit check cannot race.
    SELECT is_active INTO v_active
      FROM borrower WHERE borrower_id = p_borrower_id
       FOR UPDATE;

    IF v_active IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Borrower not found';
    END IF;
    IF NOT v_active THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Borrower is inactive';
    END IF;

    SELECT COUNT(*) INTO v_open_loans
      FROM loan
     WHERE borrower_id = p_borrower_id
       AND return_date IS NULL;

    IF v_open_loans >= v_max_loans THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Borrower has reached the maximum number of open loans';
    END IF;

    IF v_block_late AND EXISTS (
           SELECT 1 FROM loan
            WHERE borrower_id = p_borrower_id
              AND return_date IS NULL
              AND due_date < CURRENT_DATE) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Borrower has overdue loans; return them before borrowing more';
    END IF;

    INSERT INTO loan (copy_id, borrower_id, loan_date, due_date)
    VALUES (p_copy_id, p_borrower_id, CURRENT_DATE, CURRENT_DATE + INTERVAL v_period DAY);

    SET p_loan_id = LAST_INSERT_ID();

    UPDATE book_copy SET status = 'On Loan' WHERE copy_id = p_copy_id;

    COMMIT;
END $$

-- -------------------------------------------------------------
-- sp_return_copy: close the open loan of a copy.
-- trg_loan_after_update then writes the RETURN_LOG row.
-- -------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_return_copy $$
CREATE PROCEDURE sp_return_copy(
    IN  p_copy_id    INT,
    OUT p_days_late  INT
)
BEGIN
    DECLARE v_loan_id  INT  DEFAULT NULL;
    DECLARE v_due      DATE DEFAULT NULL;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    SELECT loan_id, due_date INTO v_loan_id, v_due
      FROM loan
     WHERE copy_id = p_copy_id
       AND return_date IS NULL
       FOR UPDATE;

    IF v_loan_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Copy is not on loan';
    END IF;

    UPDATE loan SET return_date = CURRENT_DATE WHERE loan_id = v_loan_id;
    UPDATE book_copy SET status = 'Available' WHERE copy_id = p_copy_id;

    SET p_days_late = GREATEST(DATEDIFF(CURRENT_DATE, v_due), 0);

    COMMIT;
END $$

-- -------------------------------------------------------------
-- sp_report_copy_lost: a borrower reports a copy on loan as lost.
-- Closes the open loan as 'Lost' (not as a return) and marks the
-- copy Lost. trg_loan_after_update logs it with outcome 'Lost'.
-- For a copy that is NOT on loan, use sp_copy_set_status instead.
-- Fines and replacement charges are out of scope.
-- -------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_report_copy_lost $$
CREATE PROCEDURE sp_report_copy_lost(IN p_copy_id INT)
BEGIN
    DECLARE v_loan_id INT DEFAULT NULL;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    SELECT loan_id INTO v_loan_id
      FROM loan
     WHERE copy_id = p_copy_id
       AND return_date IS NULL
       FOR UPDATE;

    IF v_loan_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Copy is not on loan';
    END IF;

    UPDATE loan
       SET return_date = CURRENT_DATE, closed_as = 'Lost'
     WHERE loan_id = v_loan_id;
    UPDATE book_copy SET status = 'Lost' WHERE copy_id = p_copy_id;

    COMMIT;
END $$


-- =============================================================
-- PART B: STANDARD OPERATIONS
-- =============================================================

-- ---------------------------- AUTHOR -------------------------

DROP PROCEDURE IF EXISTS sp_author_insert $$
CREATE PROCEDURE sp_author_insert(IN p_full_name VARCHAR(255), OUT p_author_id INT)
BEGIN
    INSERT INTO author (full_name) VALUES (TRIM(p_full_name));
    SET p_author_id = LAST_INSERT_ID();
END $$

DROP PROCEDURE IF EXISTS sp_author_update $$
CREATE PROCEDURE sp_author_update(IN p_author_id INT, IN p_full_name VARCHAR(255))
BEGIN
    IF NOT EXISTS (SELECT 1 FROM author WHERE author_id = p_author_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Author not found';
    END IF;
    UPDATE author SET full_name = TRIM(p_full_name) WHERE author_id = p_author_id;
END $$

DROP PROCEDURE IF EXISTS sp_author_delete $$
CREATE PROCEDURE sp_author_delete(IN p_author_id INT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM author WHERE author_id = p_author_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Author not found';
    END IF;
    IF EXISTS (SELECT 1 FROM book_author WHERE author_id = p_author_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Author is linked to books and cannot be deleted';
    END IF;
    DELETE FROM author WHERE author_id = p_author_id;
END $$

DROP PROCEDURE IF EXISTS sp_author_get_by_id $$
CREATE PROCEDURE sp_author_get_by_id(IN p_author_id INT)
BEGIN
    SELECT a.author_id, a.full_name,
           (SELECT COUNT(*) FROM book_author ba WHERE ba.author_id = a.author_id) AS book_count
      FROM author a
     WHERE a.author_id = p_author_id;
END $$

DROP PROCEDURE IF EXISTS sp_author_list_page $$
CREATE PROCEDURE sp_author_list_page(IN p_page INT, IN p_page_size INT, IN p_search VARCHAR(255))
BEGIN
    DECLARE v_offset INT;
    IF p_page < 1 OR p_page_size NOT BETWEEN 1 AND 100 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Page must be >= 1 and page size between 1 and 100';
    END IF;
    SET v_offset = (p_page - 1) * p_page_size;

    SELECT author_id, full_name, COUNT(*) OVER () AS total_rows
      FROM author
     WHERE p_search IS NULL OR full_name LIKE CONCAT('%', p_search, '%')
     ORDER BY full_name, author_id
     LIMIT v_offset, p_page_size;
END $$

-- ----------------------------- BOOK --------------------------

DROP PROCEDURE IF EXISTS sp_book_insert $$
CREATE PROCEDURE sp_book_insert(
    IN  p_isbn              VARCHAR(13),
    IN  p_title             VARCHAR(500),
    IN  p_publication_year  INT,
    OUT p_book_id           INT
)
BEGIN
    INSERT INTO book (isbn, title, publication_year)
    VALUES (TRIM(p_isbn), TRIM(p_title), p_publication_year);
    SET p_book_id = LAST_INSERT_ID();
END $$

DROP PROCEDURE IF EXISTS sp_book_update $$
CREATE PROCEDURE sp_book_update(
    IN p_book_id           INT,
    IN p_isbn              VARCHAR(13),
    IN p_title             VARCHAR(500),
    IN p_publication_year  INT
)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM book WHERE book_id = p_book_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Book not found';
    END IF;
    UPDATE book
       SET isbn = TRIM(p_isbn), title = TRIM(p_title), publication_year = p_publication_year
     WHERE book_id = p_book_id;
END $$

DROP PROCEDURE IF EXISTS sp_book_delete $$
CREATE PROCEDURE sp_book_delete(IN p_book_id INT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM book WHERE book_id = p_book_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Book not found';
    END IF;
    IF EXISTS (SELECT 1 FROM book_copy WHERE book_id = p_book_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Book has copies and cannot be deleted';
    END IF;
    DELETE FROM book WHERE book_id = p_book_id;   -- book_author rows cascade
END $$

DROP PROCEDURE IF EXISTS sp_book_add_author $$
CREATE PROCEDURE sp_book_add_author(IN p_book_id INT, IN p_author_id INT, IN p_author_order TINYINT UNSIGNED)
BEGIN
    INSERT INTO book_author (book_id, author_id, author_order)
    VALUES (p_book_id, p_author_id, p_author_order);
END $$

DROP PROCEDURE IF EXISTS sp_book_remove_author $$
CREATE PROCEDURE sp_book_remove_author(IN p_book_id INT, IN p_author_id INT)
BEGIN
    DELETE FROM book_author WHERE book_id = p_book_id AND author_id = p_author_id;
END $$

DROP PROCEDURE IF EXISTS sp_book_get_by_id $$
CREATE PROCEDURE sp_book_get_by_id(IN p_book_id INT)
BEGIN
    SELECT book_id, isbn, title, publication_year, authors, total_copies, available_copies
      FROM vw_book_availability
     WHERE book_id = p_book_id;
END $$

-- Catalogue search: p_search matches title, author or exact ISBN.
-- Pass NULL to list everything.
DROP PROCEDURE IF EXISTS sp_book_list_page $$
CREATE PROCEDURE sp_book_list_page(IN p_page INT, IN p_page_size INT, IN p_search VARCHAR(255))
BEGIN
    DECLARE v_offset INT;
    IF p_page < 1 OR p_page_size NOT BETWEEN 1 AND 100 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Page must be >= 1 and page size between 1 and 100';
    END IF;
    SET v_offset = (p_page - 1) * p_page_size;

    SELECT book_id, isbn, title, publication_year, authors,
           total_copies, available_copies,
           COUNT(*) OVER () AS total_rows
      FROM vw_book_availability
     WHERE p_search IS NULL
        OR isbn = p_search
        OR title LIKE CONCAT('%', p_search, '%')
        OR authors LIKE CONCAT('%', p_search, '%')
     ORDER BY title, book_id
     LIMIT v_offset, p_page_size;
END $$

-- -------------------------- BOOK_COPY ------------------------

DROP PROCEDURE IF EXISTS sp_copy_insert $$
CREATE PROCEDURE sp_copy_insert(
    IN  p_book_id        INT,
    IN  p_barcode        VARCHAR(20),
    IN  p_acquired_date  DATE,          -- NULL = today
    OUT p_copy_id        INT
)
BEGIN
    INSERT INTO book_copy (book_id, barcode, acquired_date)
    VALUES (p_book_id, TRIM(p_barcode), COALESCE(p_acquired_date, CURRENT_DATE));
    SET p_copy_id = LAST_INSERT_ID();
END $$

-- Changes barcode and acquisition date. Status is changed only by
-- checkout/return or sp_copy_set_status.
DROP PROCEDURE IF EXISTS sp_copy_update $$
CREATE PROCEDURE sp_copy_update(IN p_copy_id INT, IN p_barcode VARCHAR(20), IN p_acquired_date DATE)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM book_copy WHERE copy_id = p_copy_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Copy not found';
    END IF;
    UPDATE book_copy
       SET barcode = TRIM(p_barcode), acquired_date = p_acquired_date
     WHERE copy_id = p_copy_id;
END $$

-- Mark a copy that is on the shelf Lost or Damaged, or Available
-- again. 'On Loan' is set only by checkout; a copy lost while on
-- loan goes through sp_report_copy_lost.
DROP PROCEDURE IF EXISTS sp_copy_set_status $$
CREATE PROCEDURE sp_copy_set_status(IN p_copy_id INT, IN p_status VARCHAR(20))
BEGIN
    IF NOT EXISTS (SELECT 1 FROM book_copy WHERE copy_id = p_copy_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Copy not found';
    END IF;
    IF p_status NOT IN ('Available', 'Lost', 'Damaged') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Status can only be set to Available, Lost or Damaged here';
    END IF;
    IF EXISTS (SELECT 1 FROM loan WHERE copy_id = p_copy_id AND return_date IS NULL) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Copy is on loan; process the return or report it lost first';
    END IF;
    UPDATE book_copy SET status = p_status WHERE copy_id = p_copy_id;
END $$

DROP PROCEDURE IF EXISTS sp_copy_delete $$
CREATE PROCEDURE sp_copy_delete(IN p_copy_id INT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM book_copy WHERE copy_id = p_copy_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Copy not found';
    END IF;
    IF EXISTS (SELECT 1 FROM loan WHERE copy_id = p_copy_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Copy has loan history; mark it Lost instead of deleting';
    END IF;
    DELETE FROM book_copy WHERE copy_id = p_copy_id;
END $$

DROP PROCEDURE IF EXISTS sp_copy_get_by_id $$
CREATE PROCEDURE sp_copy_get_by_id(IN p_copy_id INT)
BEGIN
    SELECT c.copy_id, c.barcode, c.status, c.acquired_date,
           b.book_id, b.isbn, b.title
      FROM book_copy c
      JOIN book b ON b.book_id = c.book_id
     WHERE c.copy_id = p_copy_id;
END $$

-- p_book_id NULL = copies of all books.
DROP PROCEDURE IF EXISTS sp_copy_list_page $$
CREATE PROCEDURE sp_copy_list_page(IN p_page INT, IN p_page_size INT, IN p_book_id INT)
BEGIN
    DECLARE v_offset INT;
    IF p_page < 1 OR p_page_size NOT BETWEEN 1 AND 100 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Page must be >= 1 and page size between 1 and 100';
    END IF;
    SET v_offset = (p_page - 1) * p_page_size;

    SELECT c.copy_id, c.barcode, c.status, c.acquired_date,
           b.book_id, b.title,
           COUNT(*) OVER () AS total_rows
      FROM book_copy c
      JOIN book b ON b.book_id = c.book_id
     WHERE p_book_id IS NULL OR c.book_id = p_book_id
     ORDER BY c.barcode
     LIMIT v_offset, p_page_size;
END $$

-- --------------------------- BORROWER ------------------------

DROP PROCEDURE IF EXISTS sp_borrower_insert $$
CREATE PROCEDURE sp_borrower_insert(
    IN  p_full_name    VARCHAR(100),
    IN  p_email        VARCHAR(255),
    IN  p_phone        VARCHAR(20),
    OUT p_borrower_id  INT
)
BEGIN
    INSERT INTO borrower (full_name, email, phone)
    VALUES (TRIM(p_full_name), LOWER(TRIM(p_email)), NULLIF(TRIM(p_phone), ''));
    SET p_borrower_id = LAST_INSERT_ID();
END $$

DROP PROCEDURE IF EXISTS sp_borrower_update $$
CREATE PROCEDURE sp_borrower_update(
    IN p_borrower_id  INT,
    IN p_full_name    VARCHAR(100),
    IN p_email        VARCHAR(255),
    IN p_phone        VARCHAR(20),
    IN p_is_active    BOOLEAN
)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM borrower WHERE borrower_id = p_borrower_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Borrower not found';
    END IF;
    UPDATE borrower
       SET full_name = TRIM(p_full_name),
           email     = LOWER(TRIM(p_email)),
           phone     = NULLIF(TRIM(p_phone), ''),
           is_active = p_is_active
     WHERE borrower_id = p_borrower_id;
END $$

DROP PROCEDURE IF EXISTS sp_borrower_delete $$
CREATE PROCEDURE sp_borrower_delete(IN p_borrower_id INT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM borrower WHERE borrower_id = p_borrower_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Borrower not found';
    END IF;
    IF EXISTS (SELECT 1 FROM loan WHERE borrower_id = p_borrower_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Borrower has loan history; deactivate instead of deleting';
    END IF;
    DELETE FROM borrower WHERE borrower_id = p_borrower_id;
END $$

DROP PROCEDURE IF EXISTS sp_borrower_get_by_id $$
CREATE PROCEDURE sp_borrower_get_by_id(IN p_borrower_id INT)
BEGIN
    SELECT br.borrower_id, br.full_name, br.email, br.phone, br.join_date, br.is_active,
           (SELECT COUNT(*) FROM loan l
             WHERE l.borrower_id = br.borrower_id AND l.return_date IS NULL) AS open_loans
      FROM borrower br
     WHERE br.borrower_id = p_borrower_id;
END $$

-- p_search matches name or email; NULL lists everyone.
DROP PROCEDURE IF EXISTS sp_borrower_list_page $$
CREATE PROCEDURE sp_borrower_list_page(IN p_page INT, IN p_page_size INT, IN p_search VARCHAR(255))
BEGIN
    DECLARE v_offset INT;
    IF p_page < 1 OR p_page_size NOT BETWEEN 1 AND 100 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Page must be >= 1 and page size between 1 and 100';
    END IF;
    SET v_offset = (p_page - 1) * p_page_size;

    SELECT borrower_id, full_name, email, phone, join_date, is_active,
           COUNT(*) OVER () AS total_rows
      FROM borrower
     WHERE p_search IS NULL
        OR full_name LIKE CONCAT('%', p_search, '%')
        OR email     LIKE CONCAT('%', p_search, '%')
     ORDER BY full_name, borrower_id
     LIMIT v_offset, p_page_size;
END $$

-- ----------------------------- LOAN --------------------------
-- Loans are created only by sp_checkout_copy and closed only by
-- sp_return_copy or sp_report_copy_lost, so there is no
-- insert/update/delete here.

DROP PROCEDURE IF EXISTS sp_loan_get_by_id $$
CREATE PROCEDURE sp_loan_get_by_id(IN p_loan_id INT)
BEGIN
    SELECT l.loan_id, l.loan_date, l.due_date, l.return_date, l.closed_as,
           l.checked_out_by, l.closed_by,
           c.copy_id, c.barcode, b.book_id, b.title,
           br.borrower_id, br.full_name AS borrower_name, br.email AS borrower_email
      FROM loan l
      JOIN book_copy c ON c.copy_id = l.copy_id
      JOIN book b      ON b.book_id = c.book_id
      JOIN borrower br ON br.borrower_id = l.borrower_id
     WHERE l.loan_id = p_loan_id;
END $$

-- p_open_only TRUE = only loans not yet returned.
-- p_borrower_id NULL = all borrowers.
DROP PROCEDURE IF EXISTS sp_loan_list_page $$
CREATE PROCEDURE sp_loan_list_page(
    IN p_page         INT,
    IN p_page_size    INT,
    IN p_open_only    BOOLEAN,
    IN p_borrower_id  INT
)
BEGIN
    DECLARE v_offset INT;
    IF p_page < 1 OR p_page_size NOT BETWEEN 1 AND 100 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Page must be >= 1 and page size between 1 and 100';
    END IF;
    SET v_offset = (p_page - 1) * p_page_size;

    SELECT l.loan_id, l.loan_date, l.due_date, l.return_date, l.closed_as,
           c.barcode, b.title, br.full_name AS borrower_name,
           l.checked_out_by, l.closed_by,
           COUNT(*) OVER () AS total_rows
      FROM loan l
      JOIN book_copy c ON c.copy_id = l.copy_id
      JOIN book b      ON b.book_id = c.book_id
      JOIN borrower br ON br.borrower_id = l.borrower_id
     WHERE (NOT p_open_only OR l.return_date IS NULL)
       AND (p_borrower_id IS NULL OR l.borrower_id = p_borrower_id)
     ORDER BY l.loan_date DESC, l.loan_id DESC
     LIMIT v_offset, p_page_size;
END $$

DELIMITER ;
