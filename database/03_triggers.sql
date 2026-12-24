-- =============================================================
-- Library Management System
-- 03_triggers.sql : triggers on LOAN
--
-- CONTENTS
--   trg_loan_before_insert  stamps checked_out_by with the staff
--                           account; fills closed_as / closed_by for
--                           loans inserted already closed (seed data)
--   trg_loan_before_update  blocks edits to a closed loan, and to the
--                           copy / borrower / loan date / lender of any
--                           loan; stamps closed_by when a loan closes
--   trg_loan_after_update   writes RETURN_LOG when a loan is closed
--                           (fired by sp_return_copy, sp_report_copy_lost)
--   trg_loan_after_insert   writes RETURN_LOG for loans inserted
--                           already closed (seed / historical data)
--
-- Who did it: USER() is the account the client logged in with, even
-- inside a SQL SECURITY DEFINER procedure (CURRENT_USER() would give
-- the procedure's definer instead). The host part is dropped.
--
-- Backend note: these run automatically; Python never calls them.
-- =============================================================

USE library_db;

DELIMITER $$

-- -------------------------------------------------------------
-- Every new loan records which staff account lent it. A loan
-- inserted already closed (historical seed data) counts as Returned
-- by the same account unless the insert says otherwise.
-- -------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_loan_before_insert $$
CREATE TRIGGER trg_loan_before_insert
BEFORE INSERT ON loan
FOR EACH ROW
BEGIN
    SET NEW.checked_out_by = SUBSTRING_INDEX(USER(), '@', 1);
    IF NEW.return_date IS NOT NULL THEN
        SET NEW.closed_as = COALESCE(NEW.closed_as, 'Returned');
        SET NEW.closed_by = SUBSTRING_INDEX(USER(), '@', 1);
    END IF;
END $$

-- -------------------------------------------------------------
-- A closed loan is final: its return date cannot be changed
-- or removed, and its copy, borrower, dates and lender cannot be
-- edited. When an open loan is closed, record who closed it.
-- -------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_loan_before_update $$
CREATE TRIGGER trg_loan_before_update
BEFORE UPDATE ON loan
FOR EACH ROW
BEGIN
    IF OLD.return_date IS NOT NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A returned loan cannot be changed';
    END IF;
    IF NEW.copy_id <> OLD.copy_id
       OR NEW.borrower_id <> OLD.borrower_id
       OR NEW.loan_date <> OLD.loan_date
       OR NEW.checked_out_by <> OLD.checked_out_by THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Copy, borrower, loan date and lender of a loan cannot be changed';
    END IF;
    IF NEW.return_date IS NOT NULL THEN
        SET NEW.closed_as = COALESCE(NEW.closed_as, 'Returned');
        SET NEW.closed_by = SUBSTRING_INDEX(USER(), '@', 1);
    END IF;
END $$

-- -------------------------------------------------------------
-- trg_loan_after_update (the planned "trg_after_return"):
-- when a loan is closed, record it in RETURN_LOG.
-- -------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_loan_after_update $$
CREATE TRIGGER trg_loan_after_update
AFTER UPDATE ON loan
FOR EACH ROW
BEGIN
    IF OLD.return_date IS NULL AND NEW.return_date IS NOT NULL THEN
        INSERT INTO return_log (loan_id, returned_at, days_late, outcome, processed_by)
        VALUES (
            NEW.loan_id,
            IF(NEW.return_date = CURRENT_DATE, NOW(), TIMESTAMP(NEW.return_date)),
            GREATEST(DATEDIFF(NEW.return_date, NEW.due_date), 0),
            NEW.closed_as,
            NEW.closed_by
        );
    END IF;
END $$

-- -------------------------------------------------------------
-- Historical loans inserted already closed (by the seed
-- script) never pass through an UPDATE, so log them on INSERT.
-- -------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_loan_after_insert $$
CREATE TRIGGER trg_loan_after_insert
AFTER INSERT ON loan
FOR EACH ROW
BEGIN
    IF NEW.return_date IS NOT NULL THEN
        INSERT INTO return_log (loan_id, returned_at, days_late, outcome, processed_by)
        VALUES (
            NEW.loan_id,
            TIMESTAMP(NEW.return_date),
            GREATEST(DATEDIFF(NEW.return_date, NEW.due_date), 0),
            NEW.closed_as,
            NEW.closed_by
        );
    END IF;
END $$

DELIMITER ;
