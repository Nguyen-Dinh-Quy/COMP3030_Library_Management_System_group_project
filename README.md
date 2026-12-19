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
| Out of scope | Fines and payments, reservations/holds, multiple branches, a self-service portal for borrowers, and a mobile app. |

The scope was chosen to fit the project deadline. A focused, well-tested checkout and return workflow is worth more than many half-finished features.

---

## Users and Permissions

| User | Who they are | What they can do |
|------|--------------|------------------|
| **Admin** | System administrator / head librarian | Everything a librarian can do, plus manage staff accounts, manage the catalogue (add, edit or remove books and copies), change configuration, and view all reports. Full database privileges through the `library_admin` role. |
| **Librarian** | Front-desk staff | Search the catalogue, register and update borrowers, check copies out, process returns, view the overdue list and the activity reports. Restricted database privileges through the `librarian` role. |
| **Borrower** | Student / staff member of the school | Not a system user in this version. Borrowers are records managed by librarians and do not log in. |

---

## Requirements

### Functional Requirements

| ID | Requirement |
|----|-------------|
| FR-1 | Store book records (ISBN, title, author, publication year) and the individual physical copies of each book. |
| FR-2 | Register and manage borrowers (name, contact details, membership status). |
| FR-3 | **Check out** an available copy to an active borrower, recording the loan date and due date (stored procedure). |
| FR-4 | **Return** a copy on loan, recording the return date and marking the copy available again (stored procedure). |
| FR-5 | Reject invalid operations: lending a copy that is already on loan, lending to an inactive borrower, lending beyond the borrower's loan limit, or returning a copy that is not on loan. |
| FR-6 | Automatically log every return in an audit table (trigger). |
| FR-7 | List all overdue loans with borrower and book details (view). |
| FR-8 | Search the catalogue by title, author or ISBN and show copy availability. Results are paginated. |
| FR-9 | Produce **daily, monthly and annual** reports of borrowing activity. |
| FR-10 | Support two database roles: **Admin** (full access, including schema and user management) and **Librarian** (day-to-day loan operations and read access to reports). |
| FR-11 | Seed the catalogue with real book metadata imported from the Open Library API. |
| FR-12 | Provide standard data operations for every core entity: insert, update, delete, select by ID, paginated select, and read-only views. |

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

## Business Process: Checkout and Return

```mermaid
flowchart TD
    A[Borrower brings a copy to the desk] --> B{Checkout or return?}

    B -->|Checkout| C[Librarian scans copy barcode and borrower ID]
    C --> D{Copy available?}
    D -->|No| X1[Reject: copy already on loan or lost]
    D -->|Yes| E{Borrower active and under loan limit?}
    E -->|No| X2[Reject: inactive borrower or limit reached]
    E -->|Yes| F[sp_checkout_copy: create loan, set due date, copy = On Loan]
    F --> G[Print or show due date]

    B -->|Return| H[Librarian scans copy barcode]
    H --> I{Open loan exists?}
    I -->|No| X3[Reject: copy is not on loan]
    I -->|Yes| J[sp_return_copy: set return date, copy = Available]
    J --> K[trg_after_return writes ReturnLog with days late]
```

---

## Planned Core Entities

| Entity | Description | Key Attributes (preliminary) |
|--------|-------------|------------------------------|
| **Book** | A title in the catalogue (one record per work/edition). | `book_id` (PK), `isbn` (UNIQUE), `title`, `author`, `publication_year` |
| **BookCopy** | A physical copy of a book that can be lent out. | `copy_id` (PK), `book_id` (FK), `barcode` (UNIQUE), `status` (Available / On Loan / Lost), `acquired_date` |
| **Borrower** | A registered library member. | `borrower_id` (PK), `full_name`, `email` (UNIQUE), `phone`, `join_date`, `is_active` |
| **Loan** | One copy lent to one borrower. | `loan_id` (PK), `copy_id` (FK), `borrower_id` (FK), `loan_date`, `due_date`, `return_date` (NULL while on loan) |

**Supporting tables:**
- `ReturnLog`: the audit table filled by the return trigger (`log_id`, `loan_id`, `returned_at`, `days_late`).
- `Setting`: key/value configuration such as library name, loan period in days, and maximum open loans per borrower.

### Relationships

- A **Book** has one or many **BookCopies** (1 : N)
- A **BookCopy** appears in zero or many **Loans** over time, with at most one open loan at a time (1 : N)
- A **Borrower** has zero or many **Loans** (1 : N)
- A **Loan** produces zero or one **ReturnLog** entry (1 : 0..1)

```mermaid
erDiagram
    BOOK ||--|{ BOOK_COPY : "has"
    BOOK_COPY ||--o{ LOAN : "is lent in"
    BORROWER ||--o{ LOAN : "makes"
    LOAN ||--o| RETURN_LOG : "is logged in"

    BOOK {
        int book_id PK
        varchar isbn UK
        varchar title
        varchar author
        int publication_year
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
    }
    RETURN_LOG {
        int log_id PK
        int loan_id FK
        datetime returned_at
        int days_late
    }
```

### Planned Database Objects

| Type | Name (planned) | Purpose |
|------|----------------|---------|
| Stored procedure | `sp_checkout_copy(copy_id, borrower_id)` | Validates and creates a loan, then sets the copy to *On Loan*. |
| Stored procedure | `sp_return_copy(copy_id)` | Closes the open loan and sets the copy to *Available*. |
| Standard operations | Insert / Update / Delete / Select by ID / Select by page, for each core entity | Basic data access used by the application. Paginated selects use `LIMIT ... OFFSET` (keyset pagination for large tables). |
| Trigger | `trg_after_return` | Writes a `ReturnLog` row whenever a loan's `return_date` is set. |
| View | `vw_overdue_loans` | Open loans past their due date, with borrower and book details. |
| View | `vw_book_availability` | Each book with its total and available copy counts, for catalogue search. |
| Views / queries | `vw_daily_activity`, `vw_monthly_activity`, `vw_annual_activity` | Borrowing and return counts per day, month and year. |
| Roles | `library_admin`, `librarian` | Admin: all privileges. Librarian: `EXECUTE` on the procedures, `SELECT` on the catalogue and views, no DDL. |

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

Open `http://127.0.0.1:5000` and sign in with a configured staff account. Use the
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

| Phase | Dates | Activities | Owner | Milestone / Deliverable |
|-------|-------|-----------|-------|-------------------------|
| 1. Scope & proposal | 9/12 – 13/12/2026 | Define library type, scope, deadline and AI usage; set up the GitHub repo | Whole team | Repository initial version submitted |
| 2. Market research | 13/12 – 14/12 | Each member studies one area of existing library systems, then the team meets to consolidate | Whole team (split by area) | Market research report |
| 3. Requirements | 14/12 | Finalise product form, features, users, tech stack and three-layer architecture | Whole team; Quy records | PRD |
| 4. Database design | 14/12 - 16/12 | Conceptual ERD, relational schema, normalisation to 3NF based on the PRD | Quan | Database design document |
| 5. Database implementation | 16/12 - 18/12 | Tables, constraints, indexes, CRUD and select-by-page operations, procedures, trigger, views, roles | Quy |  scripts run cleanly |
| 6. UI/UX design | 21/12 - 23/12 | Mockups for every screen, with shared components | Phong | UI/UX mockups |
| 7. Data population & application | 18/12 - 21/12 | Import books from Open Library, generate borrowers, copies and ~1 year of loan history; build the Flask pages | Phuong, Phong | Seeded database, working web demo |
| 8. Testing | 21/12 | Valid and invalid checkout/return cases, role permissions, report accuracy, UI consistency, query performance | Phong (whole team fixes) | Test log |
| 9. Documentation | 22/12 | Consolidate the documents; write the user guide | Phong, Quy | SRS, user guide |
| 10. Final delivery | 25/12 - 28/12 | Slides on design rationale, SQL and optimisation; demo rehearsal | Whole team | Final submission & presentation |
