# Library Management System requirements

## Scope

The system supports staff at a single library. Staff maintain the catalogue and borrower records, lend and return physical copies, inspect overdue loans, and view activity reports. Borrowers have no sign-in. Fines, reservations and branch transfers are outside the project scope.

| Requirement | Acceptance criteria |
| --- | --- |
| Staff access | A configured librarian can search, register and edit borrowers, circulate copies, and view reports. An administrator can also manage books, authors, copies, borrower deletion and settings. Staff account configuration is handled in MySQL. |
| Catalogue | Staff can search by title, author or ISBN, see availability, and open each title to inspect its physical copies and their barcodes. Results are paginated. |
| Borrowers | Staff can find a borrower by name or email and update their details and active status. An administrator can delete an eligible borrower. Loan history is preserved. |
| Checkout | An available barcode can be checked out to an active borrower under their open-loan limit. The system records a loan, displays its due date and changes the copy status. Rejected checkouts leave the copy unchanged. |
| Return | Returning a borrowed barcode closes the open loan, makes the copy available, reports days late, and records an audit entry. A repeated return is rejected. |
| Overdue loans | Staff can view open loans whose due date has passed, with borrower, title and days overdue. |
| Reports | Staff can view daily, monthly and annual loan and return activity drawn from the database. |
| Settings | An administrator can change the library name, loan period and maximum open loans. Checkout uses the configured limits. |
| Demo data | The book importer accepts Open Library data. The activity seeder creates physical copies, synthetic borrowers and loan history. |

## Implementation and quality requirements

- Flask routes and Jinja templates render the interface. Services validate inputs and orchestrate workflows. Repositories call MySQL through parameterized queries and stored procedures.
- The schema tracks books, authors, book-author links, physical copies, borrowers, loans, return audit entries and settings. The SQL scripts and ERD define the exact fields and keys.
- Checkout and return must preserve consistency across loan and copy records. MySQL constraints, transactions and the return trigger enforce rules even outside the web interface.
- Staff routes require a signed-in session, admin actions require the administrator role, and POST forms require a valid form token. Database grants provide a second authorization layer.
- Shared forms and tables provide consistent labels, feedback, and keyboard focus. Table areas can scroll horizontally on small screens.
- The repository setup and seed instructions must allow a clean demo rebuild. Query-performance claims require separate execution-plan or timing evidence.
