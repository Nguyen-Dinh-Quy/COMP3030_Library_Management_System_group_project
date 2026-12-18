-- =============================================================
-- Library Management System
-- 03_triggers.sql : triggers on LOAN
--
-- CONTENTS
--   trg_loan_before_update  blocks edits to a returned loan, and to
--                           the copy / borrower / loan date of any loan
--   trg_loan_after_update   writes RETURN_LOG when a loan is closed
--                           (fired by sp_return_copy)
--   trg_loan_after_insert   writes RETURN_LOG for loans inserted
--                           already returned (seed / historical data)
--
-- Backend note: these run automatically; Python never calls them.
-- =============================================================

USE library_db;

DELIMITER $$

-- -------------------------------------------------------------
-- A returned loan is final: its return date cannot be changed
-- or removed, and its copy, borrower and dates cannot be edited.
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
       OR NEW.loan_date <> OLD.loan_date THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Copy, borrower and loan date of a loan cannot be changed';
    END IF;
END $$

-- -------------------------------------------------------------
-- trg_loan_after_update (the planned "trg_after_return"):
-- when a loan is closed, record the return in RETURN_LOG.
-- -------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_loan_after_update $$
CREATE TRIGGER trg_loan_after_update
AFTER UPDATE ON loan
FOR EACH ROW
BEGIN
    IF OLD.return_date IS NULL AND NEW.return_date IS NOT NULL THEN
        INSERT INTO return_log (loan_id, returned_at, days_late)
        VALUES (
            NEW.loan_id,
            IF(NEW.return_date = CURRENT_DATE, NOW(), TIMESTAMP(NEW.return_date)),
            GREATEST(DATEDIFF(NEW.return_date, NEW.due_date), 0)
        );
    END IF;
END $$

-- -------------------------------------------------------------
-- Historical loans inserted already returned (by the seed
-- script) never pass through an UPDATE, so log them on INSERT.
-- -------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_loan_after_insert $$
CREATE TRIGGER trg_loan_after_insert
AFTER INSERT ON loan
FOR EACH ROW
BEGIN
    IF NEW.return_date IS NOT NULL THEN
        INSERT INTO return_log (loan_id, returned_at, days_late)
        VALUES (
            NEW.loan_id,
            TIMESTAMP(NEW.return_date),
            GREATEST(DATEDIFF(NEW.return_date, NEW.due_date), 0)
        );
    END IF;
END $$

DELIMITER ;
