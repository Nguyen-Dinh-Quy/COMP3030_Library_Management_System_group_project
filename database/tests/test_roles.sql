-- =============================================================
-- tests/test_roles.sql : run as the LIBRARIAN account, with --force
--     mysql -u lib_desk -p --force < database/tests/test_roles.sql
-- Expected: the "Allowed" statements run (the lost-copy call
-- reaches the procedure and fails only with "Copy is not on loan");
-- the last three fail with "command denied" errors.
-- =============================================================
USE library_db;

-- Allowed
CALL sp_borrower_insert('Role Test', 'role.test@test.edu', NULL, @id);
SELECT @id AS borrower_created_by_librarian;
CALL sp_book_list_page(1, 5, NULL);
SELECT COUNT(*) AS overdue_loans FROM vw_overdue_loans;
SELECT * FROM vw_book_demand ORDER BY loans_last_90_days DESC LIMIT 5;
CALL sp_report_copy_lost(999999);

-- Must be DENIED
INSERT INTO borrower (full_name, email) VALUES ('Direct Insert', 'direct@test.edu');
CALL sp_book_delete(1);
DROP TABLE setting;
