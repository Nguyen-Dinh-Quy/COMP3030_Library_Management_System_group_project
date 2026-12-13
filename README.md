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

**Scope.** To keep the project focused and well tested, the following are **out of scope**: fines and payments, reservations/holds, and multiple library branches.

---

## Requirements

### Functional Requirements

| ID | Requirement |
|----|-------------|
| FR-1 | Store book records (ISBN, title, author, publication year) and the individual physical copies of each book. |
| FR-2 | Register and manage borrowers (name, contact details, membership status). |
| FR-3 | **Check out** an available copy to an active borrower, recording the loan date and due date (stored procedure). |
| FR-4 | **Return** a copy on loan, recording the return date and marking the copy available again (stored procedure). |
| FR-5 | Reject invalid operations: lending a copy that is already on loan, lending to an inactive borrower, or returning a copy that is not on loan. |
| FR-6 | Automatically log every return in an audit table (trigger). |
| FR-7 | List all overdue loans with borrower and book details (view). |
| FR-8 | Search the catalogue by title, author or ISBN and show copy availability. |
| FR-9 | Produce **daily, monthly and annual** reports of borrowing activity. |
| FR-10 | Support two database roles: **Admin** (full access, including schema and user management) and **Librarian** (day-to-day loan operations and read access to reports). |
| FR-11 | Seed the catalogue with real book metadata imported from the Open Library API. |

### Non-functional Requirements

| ID | Category | Requirement |
|----|----------|-------------|
| NFR-1 | Data integrity | Primary keys, foreign keys, `UNIQUE`, `NOT NULL` and `CHECK` constraints enforce validity at the database level. |
| NFR-2 | Consistency | Checkout and return run inside transactions, so a failed step leaves no partial changes. |
| NFR-3 | Security | Least-privilege MySQL roles. The web app connects as a non-root user, and all queries are parameterised to prevent SQL injection. |
| NFR-4 | Performance | Indexes on common lookup columns (ISBN, title, borrower email, loan dates), so searches and reports stay fast with thousands of loan records. |
| NFR-5 | Usability | A simple web interface lets a librarian complete a checkout or return in a few clicks. |
| NFR-6 | Maintainability | The schema, procedures, triggers, views and seed scripts are version-controlled as SQL/Python files and can be rebuilt from scratch with one command sequence. |
| NFR-7 | Privacy | Borrower data used for development and demos is synthetic (generated with Faker). |

---

## Planned Core Entities

| Entity | Description | Key Attributes (preliminary) |
|--------|-------------|------------------------------|
| **Book** | A title in the catalogue (one record per work/edition). | `book_id` (PK), `isbn` (UNIQUE), `title`, `author`, `publication_year` |
| **BookCopy** | A physical copy of a book that can be lent out. | `copy_id` (PK), `book_id` (FK), `barcode` (UNIQUE), `status` (Available / On Loan / Lost), `acquired_date` |
| **Borrower** | A registered library member. | `borrower_id` (PK), `full_name`, `email` (UNIQUE), `phone`, `join_date`, `is_active` |
| **Loan** | One copy lent to one borrower. | `loan_id` (PK), `copy_id` (FK), `borrower_id` (FK), `loan_date`, `due_date`, `return_date` (NULL while on loan) |

**Supporting table:** `ReturnLog` — the audit table filled by the return trigger (`log_id`, `loan_id`, `returned_at`, `days_late`).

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
| Trigger | `trg_after_return` | Writes a `ReturnLog` row whenever a loan's `return_date` is set. |
| View | `vw_overdue_loans` | Open loans past their due date, with borrower and book details. |
| Views / queries | `vw_daily_activity`, `vw_monthly_activity`, `vw_annual_activity` | Borrowing and return counts per day, month and year. |
| Roles | `library_admin`, `librarian` | Admin: all privileges. Librarian: `EXECUTE` on the procedures, `SELECT` on the catalogue and views, no DDL. |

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
| Design | ERD drawn in MySQL Workbench / draw.io |
| Version control | Git & GitHub |

### Planned Repository Structure

```
├── database/
│   ├── 01_schema.sql          # tables, constraints, indexes
│   ├── 02_procedures.sql      # checkout / return procedures
│   ├── 03_triggers.sql        # return audit trigger
│   ├── 04_views.sql           # overdue + report views
│   └── 05_roles.sql           # admin & librarian roles
├── scripts/
│   ├── seed_books.py          # import books from Open Library
│   └── seed_activity.py       # generate borrowers, copies and loan history
├── app/                       # Flask web application
├── docs/                      # ERD, report, screenshots
└── README.md
```

---

## 👥 Team Members and Roles

| Name | Student ID | Role | Main Responsibilities |
|------|-----------|------|-----------------------|
| `Nguyen Dinh Quy` | `V202502731` | Project Lead & Database Designer | ERD, normalisation, schema & constraints, coordination |
| `<Do Viet Phuong>` | `V202502638` | Database Developer | Stored procedures, triggers, views, roles & permissions |
| `<Le Anh Quan>` | `<ID>` | Backend Developer | Flask app, Open Library import, seed scripts |
| `Tran Tuan Phong>` | `V202502349` | Frontend, Testing & Documentation | UI pages, test cases for checkout/return, report & README |

---

## 📅 Project Timeline

| Phase | Dates | Activities | Milestone / Deliverable |
|-------|-------|-----------|-------------------------|
| 1. Proposal | `<dd/mm>` – 13/12/2026 | Choose topic, define scope and requirements, set up the GitHub repo | ✅ Repository + README submitted |
| 2. Database design | `<dd/mm>` – `<dd/mm>` | Conceptual ERD, relational schema, normalisation to 3NF | ERD + schema design document |
| 3. Implementation (DB) | `<dd/mm>` – `<dd/mm>` | Create tables, constraints, indexes, procedures, trigger, views, roles | `database/*.sql` scripts run cleanly |
| 4. Data population | `<dd/mm>` – `<dd/mm>` | Import books from Open Library, generate borrowers, copies and ~1 year of loan history | Seeded database |
| 5. Application | `<dd/mm>` – `<dd/mm>` | Flask pages for catalogue search, checkout, return, overdue list and reports | Working web demo |
| 6. Testing | `<dd/mm>` – `<dd/mm>` | Test valid and invalid checkout/return cases, role permissions and report accuracy | Test log |
| 7. Final delivery | `<dd/mm>` | Final report, slides, demo rehearsal | Final submission & presentation |

---

