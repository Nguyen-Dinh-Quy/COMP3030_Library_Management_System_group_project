-- =============================================================
-- Library Management System
-- tests/test_workflow.sql : automated checks for the rules
--
-- Run on a FRESHLY BUILT database, as root:
--     mysql -u root -p < database/tests/test_workflow.sql
-- It adds test rows (barcodes starting TEST-), so rebuild the
-- database afterwards (run 01-05 again) before seeding real data.
-- Prints one row per test with PASS / FAIL, then a summary.
-- =============================================================

USE library_db;

DROP TABLE IF EXISTS test_result;
CREATE TABLE test_result (
    test_no  INT AUTO_INCREMENT PRIMARY KEY,
    name     VARCHAR(200),
    passed   BOOLEAN,
    detail   VARCHAR(500)
);

DELIMITER $$

-- Record a PASS/FAIL for a condition.
DROP PROCEDURE IF EXISTS t_assert $$
CREATE PROCEDURE t_assert(IN p_name VARCHAR(200), IN p_ok BOOLEAN, IN p_detail VARCHAR(500))
BEGIN
    INSERT INTO test_result (name, passed, detail) VALUES (p_name, COALESCE(p_ok, FALSE), p_detail);
END $$

-- Run a statement that MUST fail with an error containing p_expected.
DROP PROCEDURE IF EXISTS t_expect_error $$
CREATE PROCEDURE t_expect_error(IN p_name VARCHAR(200), IN p_sql TEXT, IN p_expected VARCHAR(200))
BEGIN
    DECLARE v_msg TEXT DEFAULT NULL;
    BEGIN
        DECLARE EXIT HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
        SET @t_sql = p_sql;
        PREPARE t_stmt FROM @t_sql;
        EXECUTE t_stmt;
        DEALLOCATE PREPARE t_stmt;
    END;
    CALL t_assert(p_name,
                  v_msg IS NOT NULL AND v_msg LIKE CONCAT('%', p_expected, '%'),
                  COALESCE(CONCAT('error: ', v_msg), 'no error was raised'));
END $$

DELIMITER ;

-- ------------------------- TEST DATA -------------------------
UPDATE setting SET setting_value = '2' WHERE setting_key = 'max_open_loans';

CALL sp_author_insert('Test Author One', @a1);
CALL sp_author_insert('Test Author Two', @a2);
CALL sp_book_insert('9780000000001', 'Test Book Alpha', 2020, @b1);
CALL sp_book_add_author(@b1, @a1, 1);
CALL sp_book_add_author(@b1, @a2, 2);
CALL sp_copy_insert(@b1, 'TEST-0001', NULL, @c1);
CALL sp_copy_insert(@b1, 'TEST-0002', NULL, @c2);
CALL sp_copy_insert(@b1, 'TEST-0003', NULL, @c3);
CALL sp_borrower_insert('Active Reader',   'active@test.edu',   '0900000001', @r_active);
CALL sp_borrower_insert('Inactive Reader', 'inactive@test.edu', NULL,         @r_inactive);
CALL sp_borrower_insert('Third Reader',    'third@test.edu',    NULL,         @r_third);
CALL sp_borrower_update(@r_inactive, 'Inactive Reader', 'inactive@test.edu', NULL, FALSE);

-- ----------------------- CHECKOUT ----------------------------
CALL sp_checkout_copy(@c1, @r_active, @loan1);
CALL t_assert('Checkout: valid checkout creates a loan', @loan1 IS NOT NULL, CONCAT('loan_id = ', @loan1));
CALL t_assert('Checkout: copy becomes On Loan',
     (SELECT status = 'On Loan' FROM book_copy WHERE copy_id = @c1), NULL);
CALL t_assert('Checkout: due date = today + loan period (14 days)',
     (SELECT due_date = CURRENT_DATE + INTERVAL 14 DAY FROM loan WHERE loan_id = @loan1), NULL);

CALL t_expect_error('Checkout: copy already on loan is rejected',
     CONCAT('CALL sp_checkout_copy(', @c1, ',', @r_third, ', @x)'), 'not available');
CALL t_expect_error('Checkout: inactive borrower is rejected',
     CONCAT('CALL sp_checkout_copy(', @c2, ',', @r_inactive, ', @x)'), 'inactive');
CALL t_expect_error('Checkout: unknown copy is rejected',
     CONCAT('CALL sp_checkout_copy(999999,', @r_active, ', @x)'), 'Copy not found');
CALL t_expect_error('Checkout: unknown borrower is rejected',
     CONCAT('CALL sp_checkout_copy(', @c2, ', 999999, @x)'), 'Borrower not found');

CALL sp_checkout_copy(@c2, @r_active, @loan2);
CALL t_expect_error('Checkout: loan limit (2) is enforced',
     CONCAT('CALL sp_checkout_copy(', @c3, ',', @r_active, ', @x)'), 'maximum number of open loans');
CALL t_assert('Checkout: rejected checkout leaves the copy Available',
     (SELECT status = 'Available' FROM book_copy WHERE copy_id = @c3), NULL);

CALL t_expect_error('Constraint: a second open loan for one copy is blocked even with direct SQL',
     CONCAT('INSERT INTO loan (copy_id, borrower_id, loan_date, due_date) VALUES (',
            @c1, ',', @r_third, ', CURRENT_DATE, CURRENT_DATE)'), 'Duplicate entry');
CALL t_expect_error('Constraint: due date before loan date is blocked',
     CONCAT('INSERT INTO loan (copy_id, borrower_id, loan_date, due_date) VALUES (',
            @c3, ',', @r_third, ', CURRENT_DATE, CURRENT_DATE - INTERVAL 1 DAY)'), 'chk_loan_due_after_loan');

-- ------------------------- RETURN ----------------------------
CALL sp_return_copy(@c1, @late1);
CALL t_assert('Return: on-time return has 0 days late', @late1 = 0, CONCAT('days_late = ', @late1));
CALL t_assert('Return: copy becomes Available',
     (SELECT status = 'Available' FROM book_copy WHERE copy_id = @c1), NULL);
CALL t_assert('Return: loan gets a return date',
     (SELECT return_date = CURRENT_DATE FROM loan WHERE loan_id = @loan1), NULL);
CALL t_assert('Trigger: return is logged in return_log',
     (SELECT COUNT(*) = 1 FROM return_log WHERE loan_id = @loan1), NULL);

CALL t_expect_error('Return: copy that is not on loan is rejected',
     CONCAT('CALL sp_return_copy(', @c1, ', @x)'), 'not on loan');
CALL t_expect_error('Trigger: a returned loan cannot be reopened',
     CONCAT('UPDATE loan SET return_date = NULL WHERE loan_id = ', @loan1), 'cannot be changed');

-- --------------------- OVERDUE + LATE RETURN -----------------
-- Simulate an old loan: copy 3 lent 30 days ago, due 16 days ago.
INSERT INTO loan (copy_id, borrower_id, loan_date, due_date)
VALUES (@c3, @r_third, CURRENT_DATE - INTERVAL 30 DAY, CURRENT_DATE - INTERVAL 16 DAY);
SET @loan3 = LAST_INSERT_ID();
UPDATE book_copy SET status = 'On Loan' WHERE copy_id = @c3;

CALL t_assert('View: overdue loan appears in vw_overdue_loans with 16 days overdue',
     (SELECT days_overdue = 16 FROM vw_overdue_loans WHERE loan_id = @loan3), NULL);
CALL t_assert('View: loans not yet due are not overdue',
     (SELECT COUNT(*) = 0 FROM vw_overdue_loans WHERE loan_id = @loan2), NULL);

CALL sp_return_copy(@c3, @late3);
CALL t_assert('Return: late return reports 16 days late', @late3 = 16, CONCAT('days_late = ', @late3));
CALL t_assert('Trigger: return_log records 16 days late',
     (SELECT days_late = 16 FROM return_log WHERE loan_id = @loan3), NULL);

-- Historical loan inserted already returned (as the seed script will do).
INSERT INTO loan (copy_id, borrower_id, loan_date, due_date, return_date)
VALUES (@c3, @r_third, '2026-01-05', '2026-01-19', '2026-01-25');
SET @loan_hist = LAST_INSERT_ID();
CALL t_assert('Trigger: historical returned loan is logged on insert, 6 days late',
     (SELECT days_late = 6 AND DATE(returned_at) = '2026-01-25' FROM return_log WHERE loan_id = @loan_hist), NULL);

-- ------------------------ OTHER RULES ------------------------
CALL t_expect_error('Copy: status cannot be changed while on loan',
     CONCAT('CALL sp_copy_set_status(', @c2, ', ''Lost'')'), 'on loan');
CALL t_expect_error('Book: a book with copies cannot be deleted',
     CONCAT('CALL sp_book_delete(', @b1, ')'), 'has copies');
CALL t_expect_error('Borrower: a borrower with loan history cannot be deleted',
     CONCAT('CALL sp_borrower_delete(', @r_active, ')'), 'deactivate');
CALL t_expect_error('Constraint: ISBN must be 10 or 13 characters',
     'CALL sp_book_insert(''12345'', ''Bad ISBN'', 2000, @x)', 'chk_book_isbn_length');
CALL t_expect_error('Constraint: duplicate borrower email is blocked',
     'CALL sp_borrower_insert(''Copycat'', ''ACTIVE@test.edu'', NULL, @x)', 'Duplicate entry');
CALL t_expect_error('Pagination: page size above 100 is rejected',
     'CALL sp_book_list_page(1, 500, NULL)', 'page size');

-- ------------------------ VIEWS ------------------------------
CALL t_assert('View: availability shows 3 copies, 2 available, authors in order',
     (SELECT total_copies = 3 AND available_copies = 2
             AND authors = 'Test Author One, Test Author Two'
        FROM vw_book_availability WHERE book_id = @b1), NULL);
CALL t_assert('Report: this month''s loans and returns match the loan table',
     (SELECT m.loans = (SELECT COUNT(*) FROM loan
                         WHERE DATE_FORMAT(loan_date, '%Y-%m') = m.activity_month)
         AND m.returns = (SELECT COUNT(*) FROM loan
                           WHERE DATE_FORMAT(return_date, '%Y-%m') = m.activity_month)
        FROM vw_monthly_activity m
       WHERE m.activity_month = DATE_FORMAT(CURRENT_DATE, '%Y-%m')), NULL);
CALL t_assert('Report: January 2026 shows the historical late return',
     (SELECT returns = 1 AND late_returns = 1 FROM vw_monthly_activity
       WHERE activity_month = '2026-01'), NULL);

-- ------------------------ RESULTS ----------------------------
SELECT test_no, IF(passed, 'PASS', 'FAIL') AS result, name, detail
  FROM test_result ORDER BY test_no;

SELECT SUM(passed) AS passed, SUM(NOT passed) AS failed, COUNT(*) AS total
  FROM test_result;

-- Clean up test helpers (test rows stay; rebuild the database).
DROP PROCEDURE IF EXISTS t_assert;
DROP PROCEDURE IF EXISTS t_expect_error;
DROP TABLE IF EXISTS test_result;
UPDATE setting SET setting_value = '5' WHERE setting_key = 'max_open_loans';
