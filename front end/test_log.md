# Integration test log

## Reporting, lost copies, and analytics rerun

The full SQL workflow and Flask integration suites ran against a freshly built fixture on MySQL 26.7. The SQL suite passed all 51 checks and the Flask suite passed all 32 checks.

- Lost-copy checks confirmed that reporting a copy lost closes the loan with a Lost outcome, records an audit entry, and prevents another checkout of that copy.
- Analytics checks confirmed the demand and weekday loan counts, excluded lost copies from circulating stock, and matched the fixture's expected 16.7% utilization. The Flask check confirmed that the demand list appeared in the app.
- Reporting checks compared the window totals with independent sums and verified that all three Flask report pages display their new columns. Daily totals run within a month, monthly totals within a year, and annual totals across years.

## Earlier baseline

Run on December 19, 2026. Baseline GitHub commit `94ceaae` plus the frontend changes in this package. Environment was Windows, Python 3.12.16, Flask 3.1.3, and MySQL 26.7.0 on an isolated loopback instance. Flask checks used its HTTP test client against real MySQL and the repository SQL workflow fixture.

| Suite | Expected | Observed |
| --- | --- | --- |
| SQL workflow | Checkout, return, overdue logic, constraints, audit, and report assertions pass | 31 passed, 0 failed |
| Flask integration | Staff sign-in, catalogue and borrower navigation, circulation, reports and authorization work against MySQL | 24 passed, 0 failed |
| SQL librarian role | Borrower insertion through a procedure and two reads succeed. Direct insertion, admin deletion and schema change are denied. | All six outcomes matched |
| Demo seed | Import real catalogue metadata and generate synthetic usage on a fresh build | 30 books, 55 copies, 80 synthetic borrowers, 1,024 loans and 6 overdue loans |

The app displayed an error for a repeated checkout and return. The successful return created exactly one audit row for the test borrower. The librarian received HTTP 403 for admin settings and catalogue administration. Admin settings saved through the web form.

## Reproduce the checks

1. Build a fresh isolated MySQL database using SQL modules 01 through 05. Run `database/tests/test_workflow.sql` with an administrator account that can create routines. The script creates fixture data.
2. Set up Python with `requirements.txt` and configure the environment variables documented in the README. With the SQL fixture still present, run this command once from the repository root. Rebuild and rerun the SQL fixture before repeating the checks.

   ```powershell
   python -c "import runpy; runpy.run_path('front end/integration_checks.py', run_name='__main__')"
   ```

3. Run `database/tests/test_roles.sql` as the librarian with the MySQL client's `--force` option so it continues after the three expected denials.

## Remaining verification

Run the seeded demo using the team's MySQL 8 environment before presenting. Automated workflow checks used the SQL fixture. The live Open Library import and activity seeder ran separately on a clean build. Browser layout on different screen sizes still needs a visual pass. Performance benchmarks and final slides remain team deliverables.

## Flask case results

- PASS Unauthenticated catalogue redirects to login
- PASS Invalid sign-in shows error
- PASS Librarian signs into live database
- PASS Author search links directly to book details
- PASS Copy barcode links to circulation
- PASS Barcode is populated on circulation form
- PASS Librarian registers a borrower
- PASS Borrower search links to edit page
- PASS Checkout displays due date
- PASS Duplicate checkout is rejected
- PASS Return displays days late
- PASS Duplicate return is rejected
- PASS Web return records one database audit row
- PASS Overdue page renders
- PASS Daily report renders actual rows
- PASS Monthly report renders actual rows
- PASS Annual report renders actual rows
- PASS Librarian cannot open admin settings
- PASS Librarian cannot open catalogue management
- PASS Administrator signs in
- PASS Admin can open books management
- PASS Admin can open authors management
- PASS Admin can open copies management
- PASS Admin can save settings
