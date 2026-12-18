-- =============================================================
-- Library Management System
-- 04_views.sql : views for the catalogue, overdue list and reports
--
-- CONTENTS (all readable by the librarian role with SELECT)
--   vw_book_availability  book + authors + total / available copies
--   vw_overdue_loans      open loans past due, with borrower contact
--                         and days_overdue
--   vw_daily_activity     loans, returns, late_returns per day
--   vw_monthly_activity   same, per month  (activity_month 'YYYY-MM')
--   vw_annual_activity    same, per year   (activity_year)
-- =============================================================

USE library_db;

-- -------------------------------------------------------------
-- vw_book_availability: each book with its authors and copy counts.
-- Authors and copies are aggregated separately, so joining both
-- does not multiply rows.
-- -------------------------------------------------------------
CREATE OR REPLACE VIEW vw_book_availability AS
SELECT b.book_id,
       b.isbn,
       b.title,
       b.publication_year,
       a.authors,
       COALESCE(c.total_copies, 0)     AS total_copies,
       COALESCE(c.available_copies, 0) AS available_copies
  FROM book b
  LEFT JOIN (
        SELECT ba.book_id,
               GROUP_CONCAT(au.full_name ORDER BY ba.author_order SEPARATOR ', ') AS authors
          FROM book_author ba
          JOIN author au ON au.author_id = ba.author_id
         GROUP BY ba.book_id
       ) a ON a.book_id = b.book_id
  LEFT JOIN (
        SELECT book_id,
               COUNT(*)                     AS total_copies,
               SUM(status = 'Available')    AS available_copies
          FROM book_copy
         GROUP BY book_id
       ) c ON c.book_id = b.book_id;

-- -------------------------------------------------------------
-- vw_overdue_loans: open loans past their due date.
-- -------------------------------------------------------------
CREATE OR REPLACE VIEW vw_overdue_loans AS
SELECT l.loan_id,
       c.copy_id,
       c.barcode,
       b.title,
       br.borrower_id,
       br.full_name                          AS borrower_name,
       br.email                              AS borrower_email,
       br.phone                              AS borrower_phone,
       l.loan_date,
       l.due_date,
       DATEDIFF(CURRENT_DATE, l.due_date)    AS days_overdue
  FROM loan l
  JOIN book_copy c ON c.copy_id = l.copy_id
  JOIN book b      ON b.book_id = c.book_id
  JOIN borrower br ON br.borrower_id = l.borrower_id
 WHERE l.return_date IS NULL
   AND l.due_date < CURRENT_DATE;

-- -------------------------------------------------------------
-- Activity reports. Each loan counts once on its loan date
-- ("loans") and once on its return date ("returns").
-- late_returns = returns made after the due date.
-- -------------------------------------------------------------
CREATE OR REPLACE VIEW vw_daily_activity AS
SELECT activity_date,
       SUM(is_loan)        AS loans,
       SUM(is_return)      AS returns,
       SUM(is_late_return) AS late_returns
  FROM (
        SELECT loan_date AS activity_date, 1 AS is_loan, 0 AS is_return, 0 AS is_late_return
          FROM loan
        UNION ALL
        SELECT return_date, 0, 1, (return_date > due_date)
          FROM loan
         WHERE return_date IS NOT NULL
       ) events
 GROUP BY activity_date;

CREATE OR REPLACE VIEW vw_monthly_activity AS
SELECT DATE_FORMAT(activity_date, '%Y-%m') AS activity_month,
       SUM(loans)        AS loans,
       SUM(returns)      AS returns,
       SUM(late_returns) AS late_returns
  FROM vw_daily_activity
 GROUP BY DATE_FORMAT(activity_date, '%Y-%m');

CREATE OR REPLACE VIEW vw_annual_activity AS
SELECT YEAR(activity_date) AS activity_year,
       SUM(loans)        AS loans,
       SUM(returns)      AS returns,
       SUM(late_returns) AS late_returns
  FROM vw_daily_activity
 GROUP BY YEAR(activity_date);
