-- =============================================================
-- Library Management System
-- 05_roles.sql : roles, privileges and example accounts
--
-- How least privilege works here:
--   Stored procedures run with their creator's rights
--   (SQL SECURITY DEFINER, MySQL's default). So the librarian role
--   gets EXECUTE on chosen procedures and SELECT on tables/views,
--   but NO direct INSERT / UPDATE / DELETE. A librarian can change
--   data only through procedures, which enforce the rules.
--
-- CONTENTS
--   role library_admin  ALL PRIVILEGES on library_db
--   role librarian      SELECT on library_db + EXECUTE on the
--                       procedures marked L in 02_procedures.sql
--   user lib_admin      gets library_admin (admin pages, maintenance)
--   user lib_desk       gets librarian (Flask app's desk account)
--
-- Run as root (or another account that can create users and roles).
-- CHANGE THE PASSWORDS before using this anywhere but your laptop.
-- =============================================================

USE library_db;

DROP USER IF EXISTS 'lib_admin'@'localhost';
DROP USER IF EXISTS 'lib_desk'@'localhost';
DROP ROLE IF EXISTS 'library_admin', 'librarian';

CREATE ROLE 'library_admin', 'librarian';

-- ------------------------- ADMIN -----------------------------
GRANT ALL PRIVILEGES ON library_db.* TO 'library_admin';

-- ------------------------ LIBRARIAN --------------------------
-- Read access to everything in the library database.
GRANT SELECT ON library_db.* TO 'librarian';

-- Day-to-day work: checkout, return, borrowers, browsing.
GRANT EXECUTE ON PROCEDURE library_db.sp_checkout_copy      TO 'librarian';
GRANT EXECUTE ON PROCEDURE library_db.sp_return_copy        TO 'librarian';
GRANT EXECUTE ON PROCEDURE library_db.sp_report_copy_lost   TO 'librarian';

GRANT EXECUTE ON PROCEDURE library_db.sp_borrower_insert    TO 'librarian';
GRANT EXECUTE ON PROCEDURE library_db.sp_borrower_update    TO 'librarian';
GRANT EXECUTE ON PROCEDURE library_db.sp_borrower_get_by_id TO 'librarian';
GRANT EXECUTE ON PROCEDURE library_db.sp_borrower_list_page TO 'librarian';

GRANT EXECUTE ON PROCEDURE library_db.sp_book_get_by_id     TO 'librarian';
GRANT EXECUTE ON PROCEDURE library_db.sp_book_list_page     TO 'librarian';
GRANT EXECUTE ON PROCEDURE library_db.sp_author_get_by_id   TO 'librarian';
GRANT EXECUTE ON PROCEDURE library_db.sp_author_list_page   TO 'librarian';
GRANT EXECUTE ON PROCEDURE library_db.sp_copy_get_by_id     TO 'librarian';
GRANT EXECUTE ON PROCEDURE library_db.sp_copy_list_page     TO 'librarian';
GRANT EXECUTE ON PROCEDURE library_db.sp_copy_set_status    TO 'librarian';  -- Lost / Damaged
GRANT EXECUTE ON PROCEDURE library_db.sp_loan_get_by_id     TO 'librarian';
GRANT EXECUTE ON PROCEDURE library_db.sp_loan_list_page     TO 'librarian';

-- Not granted to librarians: catalogue changes (book, author, copy
-- insert/update/delete), borrower delete, settings, and any DDL.

-- --------------------- EXAMPLE ACCOUNTS ----------------------
-- lib_admin : for the admin pages and running maintenance scripts
-- lib_desk  : the account the Flask app uses for librarian work
CREATE USER 'lib_admin'@'localhost' IDENTIFIED BY 'ChangeMe_Admin_123!';
CREATE USER 'lib_desk'@'localhost'  IDENTIFIED BY 'ChangeMe_Desk_123!';

GRANT 'library_admin' TO 'lib_admin'@'localhost';
GRANT 'librarian'     TO 'lib_desk'@'localhost';

-- Roles are inactive at login unless set as default.
SET DEFAULT ROLE 'library_admin' TO 'lib_admin'@'localhost';
SET DEFAULT ROLE 'librarian'     TO 'lib_desk'@'localhost';
