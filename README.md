# Library Management System

> **Course:** Database and Database Systems group project

---

## Brief description

Small libraries often track book loans in spreadsheets or on paper. With these, it is hard to know which copies are on the shelf, who is holding a book, and which loans are overdue. Reporting on borrowing activity becomes a manual chore.

This project builds a **relational database system for a small library**, centred on one core workflow: **checking book copies out to borrowers and returning them.** The database enforces the business rules directly through constraints, stored procedures, triggers and views. A lightweight Python web interface lets librarians run the daily workflow and view reports.

**Problem it solves**

- Shows in real time which copies are available, on loan, or overdue
- Prevents invalid operations, such as lending a copy that is already out or returning a copy twice
- Keeps an audit trail of returns
- Produces daily, monthly and annual borrowing reports
- Controls access, so administrators and librarians get different permissions

---

## Project Scope

| Question | Decision |
|----------|----------|
| What kind of library? | A **single school / university library**, such as a faculty or campus library, with one location and one catalogue. |
| Reusable by other libraries? | Yes, by **any single-branch library**. Library-specific values (library name, loan period, maximum loans per borrower) are stored as configuration, not hard-coded, so another library can deploy the system without code changes. |
| Chains / multiple branches? | **No.** A network of libraries under one management would need branch-level stock, transfers between branches and per-branch reporting. That does not fit the course timeline. |
| Product form | A **web application** used by library staff in a browser. |
| Out of scope | Fines and payments, reservations/holds, multiple branches, a self-service portal for borrowers, and a mobile app. Loan renewals, separate limits for students and staff, and automatic email reminders are planned future work (see [Peer Review Response](#peer-review-response)). |

The scope was chosen to fit the project deadline. A focused, well-tested checkout and return workflow is worth more than many half-finished features.

---

## Users and Permissions

| User | Who they are | What they can do |
|------|--------------|------------------|
| **Admin** | System administrator / head librarian | Everything a librarian can do, plus manage staff accounts (in MySQL, not in the web app), manage the catalogue (add, edit or remove books and copies), change configuration, and view all reports. Full database privileges through the `library_admin` role. |
| **Librarian** | Front-desk staff | Search the catalogue, register and update borrowers, check copies out, process returns, view the overdue list and the activity reports. Restricted database privileges through the `librarian` role. |
| **Borrower** | Student / staff member of the school | Not a system user in this version. Borrowers are records managed by librarians and do not log in. |

---

## Requirements

### Functional Requirements

| ID | Requirement |
|----|-------------|
| FR-1 | Store book records (ISBN, title, one or more authors in byline order, publication year) and the individual physical copies of each book. |
| FR-2 | Register and manage borrowers (name, contact details, membership status). |
| FR-3 | **Check out** an available copy to an active borrower, recording the loan date and due date (stored procedure). |
| FR-4 | **Return** a copy on loan, recording the return date and marking the copy available again (stored procedure). |
| FR-5 | Reject invalid operations: lending a copy that is already on loan, lending to an inactive borrower, lending beyond the borrower's loan limit, lending to a borrower with an overdue loan (configurable), or returning a copy that is not on loan. |
| FR-6 | Automatically log every closed loan (returned or lost) in an audit table, with the staff account that processed it (trigger). |
| FR-7 | List all overdue loans with borrower and book details (view). |
| FR-8 | Search the catalogue by title, author or ISBN and show copy availability. Results are paginated. |
| FR-9 | Produce **daily, monthly and annual** reports of borrowing activity. |
| FR-10 | Support two database roles: **Admin** (full access, including schema and user management) and **Librarian** (day-to-day loan operations and read access to reports). |
| FR-11 | Seed the catalogue with real book metadata imported from the Open Library API. |
| FR-12 | Provide standard data operations for every core entity: insert, update, delete, select by ID, paginated select, and read-only views. |
| FR-13 | Report a copy on loan as **lost**, closing its loan without counting it as a return; mark copies on the shelf as Lost or Damaged. |
| FR-14 | Show a **borrowing analytics** dashboard: most borrowed books, books with consistently low availability, and peak borrowing days and months, to support purchasing decisions. |

### Non-functional Requirements

| ID | Category | Requirement |
|----|----------|-------------|
| NFR-1 | Data integrity | Primary keys, foreign keys, `UNIQUE`, `NOT NULL` and `CHECK` constraints enforce validity at the database level. |
| NFR-2 | Consistency | Checkout and return run inside transactions, so a failed step leaves no partial changes. |
| NFR-3 | Security | Least-privilege MySQL roles. The web app connects as a non-root user, and all queries are parameterised to prevent SQL injection. |
| NFR-4 | Performance | Indexes on common lookup columns (ISBN, title, borrower email, loan dates), checked with `EXPLAIN`, so searches and reports stay fast with thousands of loan records. |
| NFR-5 | Usability | A simple web interface lets a librarian complete a checkout or return in a few clicks. Forms and tables use shared, consistent UI components. |
| NFR-6 | Maintainability | Three-layer architecture. The schema, procedures, triggers, views and seed scripts are version-controlled as SQL/Python files and can be rebuilt from scratch with one command sequence. |
| NFR-7 | Privacy | Borrower data used for development and demos is synthetic (generated with Faker). |
| NFR-8 | Portability | Library-specific settings are configurable, so the system can be reused by another single-branch library. |

---

## Business Rules

These rules are enforced by the database (constraints, `sp_checkout_copy`, `sp_return_copy`, `sp_report_copy_lost` and the loan triggers), so the web app cannot bypass them.

| Question | Rule |
|----------|------|
| Who can borrow? | An **active** borrower with fewer open loans than `max_open_loans` (setting, default 5). Loans last `loan_period_days` (setting, default 14). |
| Can borrowers with overdue books keep borrowing? | **No**, by default. A borrower who has an open loan past its due date is refused until it is returned. A library can switch this off with the `block_overdue_borrowers` setting (admin *Settings* page). |
| What if a borrowed copy is reported lost? | The librarian uses **Report lost** (`sp_report_copy_lost`). The loan is closed with outcome *Lost*, not counted as a return, and the copy becomes *Lost*. The audit log and the activity reports show lost copies separately. Fines and replacement charges are out of scope. |
| What if a copy is damaged? | It is returned normally, then marked *Damaged* (`sp_copy_set_status`). Damaged and lost copies cannot be lent until an admin marks them *Available* again. A copy that has ever been lent is never deleted, only marked. |
| Do students and staff get different limits? | **Not in this version.** All borrowers share the same limits from `setting`. Per-type limits are planned future work (see [Peer Review Response](#peer-review-response)). |
| Who processed each loan and return? | Every loan stores `checked_out_by` and `closed_by`, and every `return_log` row stores `processed_by`: the MySQL staff account that did it. The loan triggers fill these from `USER()`, so callers cannot fake them. To tell individual librarians apart, give each one their own MySQL account with the `librarian` role. The web app currently signs every librarian in through one shared account (`LIBRARY_DESK_USER`), so web actions are recorded under that account until per-librarian sign-in is added. |
| Can loan history be edited or deleted? | No. A closed loan cannot be changed (trigger), and foreign keys use `ON DELETE RESTRICT`: a borrower with loan history is deactivated instead of deleted, and a copy with history is marked *Lost* instead of deleted. |

---

## Business Process: Checkout and Return

```mermaid
flowchart TD
    A[Borrower brings a copy to the desk] --> B{Checkout, return or lost?}

    B -->|Checkout| C[Librarian scans copy barcode and borrower ID]
    C --> D{Copy available?}
    D -->|No| X1[Reject: copy on loan, lost or damaged]
    D -->|Yes| E{Borrower active, under loan limit and no overdue loans?}
    E -->|No| X2[Reject: inactive, limit reached or overdue loans]
    E -->|Yes| F[sp_checkout_copy: create loan, set due date, copy = On Loan]
    F --> G[Show due date; loan records the librarian's account]

    B -->|Return| H[Librarian scans copy barcode]
    H --> I{Open loan exists?}
    I -->|No| X3[Reject: copy is not on loan]
    I -->|Yes| J[sp_return_copy: close loan as Returned, copy = Available]
    J --> K[trg_loan_after_update writes ReturnLog: days late, outcome, librarian]

    B -->|Reported lost| L[Librarian scans copy barcode]
    L --> M{Open loan exists?}
    M -->|No| X3
    M -->|Yes| N[sp_report_copy_lost: close loan as Lost, copy = Lost]
    N --> K
```

---

## Core Entities

| Entity | Description | Key Attributes |
|--------|-------------|----------------|
| **Book** | A title in the catalogue (one record per work/edition). | `book_id` (PK), `isbn` (UNIQUE), `title`, `publication_year` |
| **Author** | A person who wrote one or more books. | `author_id` (PK), `full_name` |
| **BookAuthor** | Links books and authors (many-to-many), keeping the byline order. | `book_id` + `author_id` (PK), `author_order` |
| **BookCopy** | A physical copy of a book that can be lent out. | `copy_id` (PK), `book_id` (FK), `barcode` (UNIQUE), `status` (Available / On Loan / Lost / Damaged), `acquired_date` |
| **Borrower** | A registered library member. | `borrower_id` (PK), `full_name`, `email` (UNIQUE), `phone`, `join_date`, `is_active` |
| **Loan** | One copy lent to one borrower. | `loan_id` (PK), `copy_id` (FK), `borrower_id` (FK), `loan_date`, `due_date`, `return_date` (NULL while open), `closed_as` (Returned / Lost), `checked_out_by`, `closed_by` |

**Supporting tables:**
- `ReturnLog`: the audit table filled by the loan triggers (`log_id`, `loan_id`, `returned_at`, `days_late`, `outcome`, `processed_by`).
- `Setting`: key/value configuration: library name, loan period in days, maximum open loans per borrower, and whether borrowers with overdue loans are blocked.

### Relationships

- A **Book** has one or many **BookCopies** (1 : N)
- A **Book** has one or many **Authors**, and an **Author** writes one or many **Books** (M : N, through **BookAuthor**)
- A **BookCopy** appears in zero or many **Loans** over time, with at most one open loan at a time (1 : N)
- A **Borrower** has zero or many **Loans** (1 : N)
- A **Loan** produces zero or one **ReturnLog** entry (1 : 0..1)

The full diagram is in [LibraryMS_ERD.drawio](LibraryMS_ERD.drawio).

```mermaid
erDiagram
    BOOK ||--|{ BOOK_COPY : "has"
    BOOK ||--|{ BOOK_AUTHOR : "is written by"
    AUTHOR ||--|{ BOOK_AUTHOR : "writes"
    BOOK_COPY ||--o{ LOAN : "is lent in"
    BORROWER ||--o{ LOAN : "makes"
    LOAN ||--o| RETURN_LOG : "is logged in"

    BOOK {
        int book_id PK
        varchar isbn UK
        varchar title
        int publication_year
    }
    AUTHOR {
        int author_id PK
        varchar full_name
    }
    BOOK_AUTHOR {
        int book_id PK, FK
        int author_id PK, FK
        tinyint author_order
    }
    BOOK_COPY {
        int copy_id PK
        int book_id FK
        varchar barcode UK
        enum status
        date acquired_date
    }
    BORROWER {
        int borrower_id PK
        varchar full_name
        varchar email UK
        varchar phone
        date join_date
        bool is_active
    }
    LOAN {
        int loan_id PK
        int copy_id FK
        int borrower_id FK
        date loan_date
        date due_date
        date return_date
        enum closed_as
        varchar checked_out_by
        varchar closed_by
    }
    RETURN_LOG {
        int log_id PK
        int loan_id FK, UK
        datetime returned_at
        int days_late
        enum outcome
        varchar processed_by
    }
    SETTING {
        varchar setting_key PK
        varchar setting_value
    }
```

### Database Objects

Each SQL file lists its objects in a CONTENTS header. The main ones:

| Type | Name | Purpose |
|------|------|---------|
| Stored procedure | `sp_checkout_copy(copy_id, borrower_id, OUT loan_id)` | Validates the business rules and creates a loan, then sets the copy to *On Loan*. |
| Stored procedure | `sp_return_copy(copy_id, OUT days_late)` | Closes the open loan as *Returned* and sets the copy to *Available*. |
| Stored procedure | `sp_report_copy_lost(copy_id)` | Closes the open loan as *Lost* and sets the copy to *Lost*. |
| Standard operations | `sp_<entity>_insert / _update / _delete / _get_by_id / _list_page` for author, book, copy and borrower; read-only `sp_loan_get_by_id` and `sp_loan_list_page` | Basic data access used by the application. Paginated selects use `LIMIT offset, size` and return the total row count on every row. |
| Triggers | `trg_loan_before_insert`, `trg_loan_before_update`, `trg_loan_after_update`, `trg_loan_after_insert` | Record which staff account lent and closed each loan, block edits to closed loans, and write a `ReturnLog` row whenever a loan is closed. |
| Views | `vw_book_availability`, `vw_overdue_loans` | Catalogue search with copy counts; open loans past their due date. |
| Views | `vw_daily_activity`, `vw_monthly_activity`, `vw_annual_activity` | Loans, returns, late returns and lost copies per day, month and year. |
| Views | `vw_book_demand`, `vw_weekday_activity` | Borrowing analytics: most borrowed books, books whose copies are out most of the time, and the busiest days of the week. |
| Roles | `library_admin`, `librarian` | Admin: all privileges. Librarian: `SELECT` plus `EXECUTE` on the day-to-day procedures only, no direct `INSERT` / `UPDATE` / `DELETE` and no DDL. |

### Concurrency and History

- **Simultaneous checkout of one copy.** `sp_checkout_copy` runs in a transaction and locks the copy and borrower rows with `SELECT ... FOR UPDATE`, so two librarians cannot lend the same copy, or push a borrower past the loan limit, at the same moment. As a second line of defence, `UNIQUE (copy_id, open_flag)` on `loan` makes a second open loan for a copy impossible even with direct SQL.
- **Partial changes.** Checkout, return and lost reports roll back completely if any step fails.
- **History.** Loans and the return log use `ON DELETE RESTRICT`, closed loans cannot be edited, and borrowers or copies with history are deactivated or marked instead of deleted.

### Query Optimisation Plan

- **Indexes:** on `book.isbn`, `book.title`, `borrower.email`, `loan(copy_id, return_date)` (to find a copy's open loan), and `loan(loan_date)` (for reports). Each index is justified by comparing `EXPLAIN` output and query timings before and after.
- **Partitioning:** evaluated for the loan history used by the annual reports, for example `PARTITION BY RANGE (YEAR(loan_date))`. MySQL does not allow foreign keys on partitioned InnoDB tables, so the team will document this trade-off and decide whether partitioning is worth it at this data size.

---

## System Architecture (Three Layers)

| Layer | Responsibility | Implementation |
|-------|----------------|----------------|
| **Presentation** | Pages, forms and tables the librarian interacts with. No SQL here. | Flask routes + Jinja2 templates, Bootstrap, shared form/table components |
| **Business logic** | Workflow rules: who may borrow, loan period, loan limit, which operation to call. | Python service modules (`services/`) |
| **Data access** | All communication with MySQL through parameterised queries and stored procedure calls. | Repository modules (`repositories/`) using `mysql-connector-python`, plus the stored procedures, triggers and views in MySQL |

---

## Tech Stack

| Layer | Technology |
|-------|-----------|
| Database | **MySQL 8.0** (stored procedures, triggers, views, roles) |
| Backend | **Python 3.11+** with **Flask** |
| DB driver | `mysql-connector-python` |
| Frontend | Jinja2 templates, HTML/CSS (Bootstrap) |
| Data import | Open Library Search API (`openlibrary.org/search.json`) via `requests` |
| Test data | `Faker`, for synthetic borrowers and historical loans |
| Design | ERD drawn in MySQL Workbench / draw.io; UI mockups in Figma |
| Version control | Git & GitHub |


### Quick start

Needs Python 3.11+ and MySQL Server 8.0 running locally.

- **Windows:** double-click `start-windows.bat`.
- **macOS:** double-click `start-mac.command` (first time only, in Terminal: `chmod +x start-mac.command`).

On first use the script creates the Python environment, then offers to build the database and load demo data. That step **deletes `library_db` if it exists** and asks for the MySQL root password. It then starts the app and opens it in the browser: `http://127.0.0.1:5000` on Windows, `http://127.0.0.1:5001` on macOS (port 5000 is used by AirPlay). To rebuild the demo data later, run `start-windows.bat -Setup` or `./start-mac.command --setup`. The manual steps are below.

### Staff accounts and passwords

The app is for library staff only, so it has no registration page. Borrowers do not sign in: a librarian adds them under **Borrowers → Register borrower**. Each staff sign-in is a MySQL account, so letting people register themselves would let anyone give themselves librarian or admin rights.

| Sign in as | Username | Demo password | MySQL role |
|---|---|---|---|
| Librarian | `lib_desk` | `ChangeMe_Desk_123!` | `librarian` |
| Administrator | `lib_admin` | `ChangeMe_Admin_123!` | `library_admin` |

The two accounts are defined in three places, which must agree:

1. **MySQL.** [`database/05_roles.sql`](database/05_roles.sql) creates the accounts and grants their roles. It runs once, as `root`, when the database is built.
2. **The app.** `STAFF` in [`app/__init__.py`](app/__init__.py) reads the usernames and passwords from the environment variables listed under [Run the Flask demo](#run-the-flask-demo). Signing in checks the details against these values, then connects to MySQL with them. Signing in never creates an account, including the first time.
3. **The start scripts.** They set `LIBRARY_DESK_PASSWORD` and `LIBRARY_ADMIN_PASSWORD` to the demo passwords only if you have not already set them.

**To change a password**, change it in MySQL and in the environment, using the same value:

```sql
-- in mysql -u root -p
ALTER USER 'lib_desk'@'localhost' IDENTIFIED BY 'NewDeskPassword_456!';
```

```powershell
# Windows: lasts for new terminals; open a new one, then start the app again
setx LIBRARY_DESK_PASSWORD "NewDeskPassword_456!"
```

```sh
# macOS: add this line to ~/.zshrc to keep it
export LIBRARY_DESK_PASSWORD='NewDeskPassword_456!'
```

For the administrator, use `'lib_admin'@'localhost'` and `LIBRARY_ADMIN_PASSWORD`. If only one side is changed, sign-in fails. Rebuilding the database (`-Setup` / `--setup`) restores the demo passwords in MySQL. After a rebuild, run `ALTER USER` again, or clear the variable so the app falls back to the demo password. Change the demo passwords before the app is used anywhere other than your own computer.

**Limitation:** the app knows exactly one librarian login and one admin login. To add another librarian, create a MySQL account and grant it `librarian`. Signing in with that account also requires a code change, so for now the front desk shares `lib_desk`. Separate per-librarian accounts are future work.

### Run the Flask demo

Requires Python 3.11+ and a local MySQL server. The build scripts **drop and
recreate** `library_db`. Use a fresh development instance.

From the repository root, use these commands in Bash or Zsh:

```sh
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt

cat database/01_schema.sql database/02_procedures.sql database/03_triggers.sql \
    database/04_views.sql database/05_roles.sql | mysql -u root -p
```

On Windows, you can apply the same five SQL files in order with MySQL Workbench.
The SQL sets up the demonstration accounts `lib_admin` and `lib_desk`. Set
their passwords as environment variables in the same terminal you use to start
Flask. If you change either password in MySQL, update its corresponding
environment variable. Replace the demonstration passwords before exposing the
app beyond your development computer.

| Environment variable | Purpose |
|---|---|
| `LIBRARY_ADMIN_PASSWORD` | Admin database and web sign-in password. Required for seeding. |
| `LIBRARY_DESK_PASSWORD` | Librarian database and web sign-in password. |
| `LIBRARY_SECRET_KEY` | Required for Flask sessions. Generate a random value with `python -c "import secrets; print(secrets.token_urlsafe(32))"`. |
| `LIBRARY_ADMIN_USER`, `LIBRARY_DESK_USER` | Optional usernames, defaulting to `lib_admin` and `lib_desk`. Configure distinct accounts with the appropriate MySQL roles. |
| `LIBRARY_DB_HOST`, `LIBRARY_DB_PORT` | Defaults to `127.0.0.1:3306`. Set `LIBRARY_DB_SOCKET` to use a Unix socket instead. |
| `LIBRARY_DB_NAME` | Defaults to `library_db`. The provided SQL modules use that name. |
| `LIBRARY_OPEN_LIBRARY_AGENT` | Optional User-Agent for the Open Library importer, including contact information if appropriate. |

```sh
python -m scripts.seed_books --query 'subject:computer_science' --limit 30
python -m scripts.seed_activity --borrowers 80
python -m flask --app app run
```

Open `http://127.0.0.1:5000` and sign in with a staff account (see [Staff accounts and passwords](#staff-accounts-and-passwords)). Use the
borrower list to look up a borrower ID and open a catalogue entry to find
copy barcodes. The circulation page calls the existing checkout and return
procedures. Overdue, daily, monthly and annual reporting use the team's SQL views.
The admin account also has catalogue and settings forms. Manage staff accounts
and role grants in MySQL.

The [Open Library Search API](https://openlibrary.org/dev/docs/api/search)
imports books with valid ISBNs and skips ISBNs already in the database. Pass
`--json path/to/search.json` to reuse a saved search response without a network
request. The second script creates demo copy barcodes prefixed with `DM-`,
synthetic borrowers with `example.invalid` emails and about a year of circulation
history. Run the scripts against a demo database. The history seeder skips
reruns when it finds its initial demo borrower. To regenerate a fresh dataset
after seeding, rebuild an isolated demo database and rerun both scripts.

The Flask routes and Jinja templates provide the presentation layer,
`app/services` contains application validation and workflow orchestration, and
`app/repositories` owns database connections, SQL, and procedure calls. The
import scripts use a separate administrator transaction to load demo data,
including historical loans that cannot be entered through today's checkout form.

### Planned Repository Structure

```
├── database/
│   ├── 01_schema.sql          # tables, constraints, indexes
│   ├── 02_procedures.sql      # checkout / return + standard CRUD procedures
│   ├── 03_triggers.sql        # return audit trigger
│   ├── 04_views.sql           # overdue, availability and report views
│   └── 05_roles.sql           # admin & librarian roles
├── scripts/
│   ├── seed_books.py          # import books from Open Library
│   └── seed_activity.py       # generate borrowers, copies and loan history
├── app/
│   ├── routes/                # presentation layer
│   ├── templates/             # Jinja2 pages and shared components
│   ├── services/              # business logic layer
│   └── repositories/          # data access layer
├── docs/
│   ├── market_research.md     # research on existing library systems
│   ├── PRD.md                 # product requirements document
│   ├── database_design.md     # ERD, schema, normalisation, design decisions
│   ├── ui_mockups/            # UI/UX mockups
│   ├── SRS.md                 # system requirements specification
│   ├── test_log.md            # test cases and results
│   └── user_guide.md          # user guide for librarians and admins
└── README.md
```

---

## Project Deliverables

| Document / Output | Content |
|-------------------|---------|
| Market research report | Features, user types and permission scopes of existing library systems, both international and Vietnamese, including the system VinUni currently uses |
| PRD (Product Requirements Document) | Final scope, users, features and requirements |
| Database design document | ERD, relational schema, normalisation to 3NF, and the reasons for each table split |
| UI/UX mockups | Screens for search, checkout, return, borrowers, overdue list and reports |
| Source code | Database scripts, seed scripts and the Flask application |
| SRS (System Requirements Specification) | Consolidated technical documentation for future development |
| Test log | Test cases, results and fixed defects |
| User guide | How librarians and admins use the system |
| Final slides | Database design rationale, SQL showcase queries, indexing and partitioning results |

---

## Use of AI Tools

AI assistants may be used to speed up writing code and documents, but:

- Every team member must understand each line of code they commit, and be able to explain it and redraw the business process diagrams without help.
- Work is split into small tasks. Each task's output is reviewed by another member through a pull request before merging.
- Generated code is checked for hard-coded values and duplicated forms. Similar screens must reuse the shared components.

---

## Team Members and Roles

| Name | Student ID | Role | Main Responsibilities |
|------|-----------|------|-----------------------|
| `Le Anh Quan` | `V202502638` | Project Lead & Database Designer | Scope, PRD, ERD, normalisation, schema & constraints, database design document, coordination |
| `Nguyen Dinh Quy` | `V202502731` | Database Developer | Stored procedures, standard CRUD operations, triggers, views, roles & permissions, indexing and partitioning analysis |
| `Do Viet Phuong` | `V202502680` | Backend Developer | Three-layer Flask application, Open Library import, seed scripts |
| `Tran Tuan Phong` | `V202502349` | Frontend, Testing & Documentation | UI/UX mockups, UI pages, test cases, SRS, user guide |

All members share the market research (one product area each) and the final slides.

---

## Project Timeline

Revised after peer review: testing now starts only after UI design and the application are finished, with time for bug fixing before documentation and delivery.

| Phase | Dates | Activities | Owner | Milestone / Deliverable |
|-------|-------|-----------|-------|-------------------------|
| 1. Scope & proposal | 9/12 – 13/12/2026 | Define library type, scope, deadline and AI usage; set up the GitHub repo | Whole team | Repository initial version submitted |
| 2. Market research | 13/12 – 14/12 | Each member studies one area of existing library systems, then the team meets to consolidate | Whole team (split by area) | Market research report |
| 3. Requirements | 14/12 | Finalise product form, features, users, tech stack and three-layer architecture | Whole team; Quy records | PRD |
| 4. Database design | 14/12 - 16/12 | Conceptual ERD, relational schema, normalisation to 3NF based on the PRD | Quan | Database design document |
| 5. Database implementation | 16/12 - 18/12 | Tables, constraints, indexes, CRUD and select-by-page operations, procedures, trigger, views, roles | Quy |  scripts run cleanly |
| 6. Data population & application | 18/12 - 23/12 | Import books from Open Library, generate borrowers, copies and ~1 year of loan history; build the Flask pages | Phuong, Phong | Seeded database, working web demo |
| 7. UI/UX design | 21/12 - 23/12 | Mockups for every screen, with shared components | Phong | UI/UX mockups |
| 8. Peer review changes | 24/12 | Business rules, lost copies, staff audit, analytics dashboard (see [Peer Review Response](#peer-review-response)) | Quy (SQL), Phuong, Phong | Updated scripts and pages |
| 9. Integration testing & bug fixing | 24/12 - 25/12 | After UI and application are complete: valid and invalid checkout/return/lost cases, role permissions, report accuracy, UI consistency, query performance | Phong (whole team fixes) | Test log |
| 10. Documentation | 25/12 - 26/12 | Consolidate the documents; write the user guide | Phong, Quy | SRS, user guide |
| 11. Final delivery | 26/12 - 28/12 | Slides on design rationale, SQL and optimisation; demo rehearsal | Whole team | Final submission & presentation |

---

## Peer Review Response

Response to the cross-group peer review of our proposal.

| Reviewer comment | Our response | Where |
|------------------|--------------|-------|
| Add a borrowing analytics dashboard (frequently borrowed books, peak periods, low availability) | **Done.** New *Analytics* page backed by two views: most borrowed books in the last 90 days, books whose copies were out most of the last 90 days (utilisation %), loans per weekday and the busiest months. | `vw_book_demand`, `vw_weekday_activity` in `database/04_views.sql`; `/analytics` page |
| Use transactions and row-level locking against simultaneous checkout | **Already in place**; now documented. | `sp_checkout_copy`; [Concurrency and History](#concurrency-and-history) |
| Create `Author` and `BookAuthor` tables for multiple authors | **Already in place**; the proposal ERD was out of date and is now updated. | `database/01_schema.sql`; [Core Entities](#core-entities) |
| Preserve historical loan records | **Already in place** (restrictive foreign keys, deactivate/mark instead of delete, closed loans locked by trigger); now documented. | [Concurrency and History](#concurrency-and-history) |
| Can borrowers with overdue books keep borrowing? | **Rule added:** no by default, configurable by the admin. | `sp_checkout_copy`, `block_overdue_borrowers` setting |
| What happens when a borrowed book is lost or damaged? | **Rule added:** *Report lost* closes the loan as Lost; damaged copies are returned and marked Damaged; neither can be lent. | `sp_report_copy_lost`, `sp_copy_set_status`; circulation page |
| Different limits for students and staff? | **Considered, deferred.** It needs a borrower-type table and changes to registration, checkout and the seed data; with the deadline we kept one set of limits. Planned as future work. | [Business Rules](#business-rules) |
| Record which librarian processed each return | **Done in the database.** Loans record the staff account that lent and closed them; the return log records who processed each return or lost report. The web app still uses one shared librarian account, so separate web logins per librarian are the next step. | `loan.checked_out_by`, `loan.closed_by`, `return_log.processed_by`; `database/03_triggers.sql` |
| Testing scheduled before UI/UX design ends | **Fixed.** Timeline revised so testing follows UI and application work. | [Project Timeline](#project-timeline) |
| Renewals, automatic due-date reminders, CSV export | **Deferred** to keep the core workflow well tested. The overdue list already gives the data for reminders. | Future work |
