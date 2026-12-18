-- =============================================================
-- build_all.sql : rebuild the whole database in one step.
-- Open a terminal in the REPOSITORY ROOT, then:
--     mysql -u root -p
--     mysql> source database/build_all.sql
-- (Works the same on Windows, macOS and Linux.)
--
-- Order matters:
--   01_schema      tables, constraints, indexes (drops the database!)
--   02_procedures  stored procedures the backend calls
--   03_triggers    automatic audit / integrity rules on loan
--   04_views       catalogue, overdue and activity report views
--   05_roles       roles, privileges and example accounts
-- =============================================================
source database/01_schema.sql
source database/02_procedures.sql
source database/03_triggers.sql
source database/04_views.sql
source database/05_roles.sql
