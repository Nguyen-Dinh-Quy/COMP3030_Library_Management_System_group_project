-- =============================================================
-- Library Management System
-- 04_views.sql : views for the catalogue, overdue list and reports
--
-- CONTENTS (all readable by the librarian role with SELECT)
--   vw_book_availability  book + authors + total / available copies
--   vw_overdue_loans      open loans past due, with borrower contact
--                         and days_overdue
--   vw_daily_activity     daily counts and month-to-date loans
--   vw_monthly_activity   monthly counts and year-to-date loans
--   vw_annual_activity    same, per year   (activity_year)
--   Borrowing analytics (dashboard, purchasing decisions):
--   vw_book_demand        per book: loans in the last 90 days and in
--                         total, and how much of the time its copies
--                         were out (utilisation_90d_pct)
--   vw_weekday_activity   loans per day of the week (peak days)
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
-- ("loans") and once on the date it was closed: as a "return"
-- if the copy came back, or as "lost" if it was reported lost.
-- late_returns = returns made after the due date.
-- -------------------------------------------------------------
CREATE OR REPLACE VIEW vw_daily_activity AS
SELECT activity_date,
       SUM(is_loan)        AS loans,
       SUM(is_return)      AS returns,
       SUM(is_late_return) AS late_returns,
       SUM(is_lost)        AS lost,
       SUM(SUM(is_loan)) OVER (
           PARTITION BY YEAR(activity_date), MONTH(activity_date)
           ORDER BY activity_date ROWS UNBOUNDED PRECEDING
       ) AS loans_month_to_date
  FROM (
        SELECT loan_date AS activity_date,
               1 AS is_loan, 0 AS is_return, 0 AS is_late_return, 0 AS is_lost
          FROM loan
        UNION ALL
        SELECT return_date, 0,
               (closed_as = 'Returned'),
               (closed_as = 'Returned' AND return_date > due_date),
               (closed_as = 'Lost')
          FROM loan
         WHERE return_date IS NOT NULL
       ) events
 GROUP BY activity_date;

CREATE OR REPLACE VIEW vw_monthly_activity AS
SELECT activity_month, loans, returns, late_returns, lost,
       SUM(loans) OVER (
           PARTITION BY LEFT(activity_month, 4)
           ORDER BY activity_month ROWS UNBOUNDED PRECEDING
       ) AS loans_year_to_date
  FROM (
       SELECT DATE_FORMAT(activity_date, '%Y-%m') AS activity_month,
              SUM(loans)        AS loans,
              SUM(returns)      AS returns,
              SUM(late_returns) AS late_returns,
              SUM(lost)         AS lost
         FROM vw_daily_activity
        GROUP BY DATE_FORMAT(activity_date, '%Y-%m')
  ) AS monthly_counts;

CREATE OR REPLACE VIEW vw_annual_activity AS
SELECT YEAR(activity_date) AS activity_year,
       SUM(loans)        AS loans,
       SUM(returns)      AS returns,
       SUM(late_returns) AS late_returns,
       SUM(lost)         AS lost,
       SUM(SUM(loans)) OVER (
           ORDER BY YEAR(activity_date) ROWS UNBOUNDED PRECEDING
       ) AS loans_to_date
  FROM vw_daily_activity
 GROUP BY YEAR(activity_date);

-- =============================================================
-- BORROWING ANALYTICS
-- =============================================================

-- -------------------------------------------------------------
-- vw_book_demand: how much each book is wanted.
--   loans_last_90_days / loans_all_time : how often it is borrowed
--   circulating_copies : copies that can still circulate
--                        (Available or On Loan)
--   utilisation_90d_pct : share of the last 90 days its circulating
--                        copies were out on loan. A book near 100%
--                        is consistently unavailable: a candidate
--                        for buying more copies (e.g. before exams).
-- Sort it in the query: by loans for "most borrowed", by
-- utilisation for "low availability".
-- -------------------------------------------------------------
CREATE OR REPLACE VIEW vw_book_demand AS
SELECT b.book_id,
       b.title,
       b.authors,
       COALESCE(c.circulating_copies, 0)  AS circulating_copies,
       b.available_copies,
       COALESCE(l.loans_last_90_days, 0)  AS loans_last_90_days,
       COALESCE(l.loans_all_time, 0)      AS loans_all_time,
       ROUND(100 * COALESCE(l.loan_days_90, 0)
                 / NULLIF(90 * c.circulating_copies, 0), 1) AS utilisation_90d_pct
  FROM vw_book_availability b
  LEFT JOIN (
        SELECT book_id, SUM(status IN ('Available', 'On Loan')) AS circulating_copies
          FROM book_copy
         GROUP BY book_id
       ) c ON c.book_id = b.book_id
  LEFT JOIN (
        SELECT bc.book_id,
               SUM(ln.loan_date >= CURRENT_DATE - INTERVAL 90 DAY) AS loans_last_90_days,
               COUNT(*)                                            AS loans_all_time,
               -- days of each loan that fall inside the last 90 days
               SUM(GREATEST(0, DATEDIFF(
                       LEAST(COALESCE(ln.return_date, CURRENT_DATE), CURRENT_DATE),
                       GREATEST(ln.loan_date, CURRENT_DATE - INTERVAL 90 DAY)))) AS loan_days_90
          FROM loan ln
          JOIN book_copy bc ON bc.copy_id = ln.copy_id
         GROUP BY bc.book_id
       ) l ON l.book_id = b.book_id;

-- -------------------------------------------------------------
-- vw_weekday_activity: loans per day of the week, all time.
-- weekday_no follows MySQL DAYOFWEEK (1 = Sunday ... 7 = Saturday);
-- ORDER BY it to list the week in order.
-- -------------------------------------------------------------
CREATE OR REPLACE VIEW vw_weekday_activity AS
SELECT DAYOFWEEK(loan_date) AS weekday_no,
       DAYNAME(loan_date)   AS weekday,
       COUNT(*)             AS loans
  FROM loan
 GROUP BY DAYOFWEEK(loan_date), DAYNAME(loan_date);
