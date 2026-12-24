import re
from datetime import date

from app.repositories.library import LibraryError


def required(value, label, limit):
    value = value.strip()
    if not value or len(value) > limit:
        raise LibraryError(f"{label} must contain 1–{limit} characters.")
    return value


def integer(value, label, low=1, high=2_147_483_647):
    try:
        parsed = int(value)
    except (ValueError, TypeError):
        parsed = low - 1
    if not low <= parsed <= high:
        raise LibraryError(f"{label} must be an integer between {low} and {high}.")
    return parsed


def normalize_isbn(value):
    return re.sub(r"[\s-]", "", value).upper()


def isbn_valid(value):
    if re.fullmatch(r"[0-9]{9}[0-9X]", value):
        digits = [int(n) for n in value[:9]] + [10 if value[-1] == "X" else int(value[-1])]
        return sum((10 - i) * n for i, n in enumerate(digits)) % 11 == 0
    if re.fullmatch(r"[0-9]{13}", value):
        return sum((1 if i % 2 == 0 else 3) * int(n)
                   for i, n in enumerate(value)) % 10 == 0
    return False


class LibraryService:
    def __init__(self, repository):
        self.repo = repository

    def checkout(self, form):
        return self.repo.checkout(required(form.get("barcode", ""), "Barcode", 20),
                                  integer(form.get("borrower_id"), "Borrower ID"))

    def return_copy(self, form):
        return self.repo.return_copy(required(form.get("barcode", ""), "Barcode", 20))

    def report_lost(self, form):
        return self.repo.report_lost(required(form.get("barcode", ""), "Barcode", 20))

    def save_borrower(self, form, borrower_id=None):
        name = required(form.get("full_name", ""), "Name", 100)
        email = required(form.get("email", ""), "Email", 255)
        if not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", email):
            raise LibraryError("Enter a valid email address.")
        phone = form.get("phone", "").strip()
        if len(phone) > 20:
            raise LibraryError("Phone number must be at most 20 characters.")
        if borrower_id is None:
            out, _ = self.repo.procedure("sp_borrower_insert", name, email, phone or None, 0)
            return out[3]
        self.repo.procedure("sp_borrower_update", borrower_id, name, email, phone or None,
                            form.get("active") == "yes")
        return borrower_id

    def save_catalogue(self, entity, action, form):
        identifier = integer(form.get("id"), "Record ID") if action in ("update", "delete") else None
        if action == "delete":
            procedure = {"books": "sp_book_delete", "authors": "sp_author_delete",
                         "copies": "sp_copy_delete"}[entity]
            self.repo.procedure(procedure, identifier)
        elif entity == "authors":
            name = required(form.get("name", ""), "Author name", 255)
            if action == "insert":
                self.repo.procedure("sp_author_insert", name, 0)
            else:
                self.repo.procedure("sp_author_update", identifier, name)
        elif entity == "books":
            title = required(form.get("title", ""), "Title", 500)
            isbn = normalize_isbn(form.get("isbn", ""))
            if not isbn_valid(isbn):
                raise LibraryError("Enter a valid ISBN-10 or ISBN-13.")
            year = form.get("year", "").strip()
            year = integer(year, "Year", 0, 2100) if year else None
            if action == "insert":
                self.repo.procedure("sp_book_insert", isbn, title, year, 0)
            else:
                self.repo.procedure("sp_book_update", identifier, isbn, title, year)
        elif entity == "copies":
            barcode = required(form.get("barcode", ""), "Barcode", 20)
            acquired = form.get("acquired", "")
            try:
                acquired = date.fromisoformat(acquired) if acquired else None
            except ValueError as exc:
                raise LibraryError("Enter a valid acquisition date.") from exc
            if action == "insert":
                book_id = integer(form.get("book_id"), "Book ID")
                self.repo.procedure("sp_copy_insert", book_id, barcode, acquired, 0)
            else:
                if acquired is None:
                    raise LibraryError("Enter the acquisition date for this copy.")
                self.repo.procedure("sp_copy_update", identifier, barcode, acquired)

    def change_author_link(self, form):
        book_id = integer(form.get("book_id"), "Book ID")
        author_id = integer(form.get("author_id"), "Author ID")
        if form.get("action") == "remove":
            self.repo.procedure("sp_book_remove_author", book_id, author_id)
        elif form.get("action") == "add":
            order = integer(form.get("order"), "Byline order", 1, 255)
            self.repo.procedure("sp_book_add_author", book_id, author_id, order)
        else:
            raise LibraryError("Unknown author action.")

    def save_settings(self, form):
        self.repo.save_settings({
            "library_name": required(form.get("library_name", ""), "Library name", 255),
            "loan_period_days": str(integer(form.get("loan_period_days"), "Loan period", 1, 365)),
            "max_open_loans": str(integer(form.get("max_open_loans"), "Open loan limit", 1, 100)),
            "block_overdue_borrowers": str(integer(form.get("block_overdue_borrowers", "1"),
                                                   "Overdue rule", 0, 1)),
        })
