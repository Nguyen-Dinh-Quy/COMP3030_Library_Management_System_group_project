-- =============================================================
-- tests/test_roles.sql : run as the LIBRARIAN account, with --force
--     mysql -u lib_desk -p --force < database/tests/test_roles.sql
-- Expected: the first three statements succeed; the last three
-- fail with "command denied" errors.
-- =============================================================
USE library_db;

-- Allowed
CALL sp_borrower_insert('Role Test', 'role.test@test.edu', NULL, @id);
SELECT @id AS borrower_created_by_librarian;
CALL sp_book_list_page(1, 5, NULL);
SELECT COUNT(*) AS overdue_loans FROM vw_overdue_loans;

-- Must be DENIED
INSERT INTO borrower (full_name, email) VALUES ('Direct Insert', 'direct@test.edu');
CALL sp_book_delete(1);
DROP TABLE setting;
