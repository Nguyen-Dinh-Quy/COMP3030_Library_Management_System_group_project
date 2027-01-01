"""Check staff workflows through Flask against the repository's MySQL test fixture.

Run from the project root on a fresh development database after loading
database/tests/test_workflow.sql. The checks create a borrower and a loan,
record a return, report a copy lost, and update library settings.
"""

import os
import re

from app import create_app
from app.repositories.connection import connect

app = create_app({"TESTING": True})


def check(name, condition):
    """Print the result and stop at the first failed check."""
    print(f"{'PASS' if condition else 'FAIL'} {name}", flush=True)
    if not condition:
        raise AssertionError(name)


def post(client, page, **fields):
    """Load the form token, submit the form, and follow the result redirect."""
    response = client.get(page)
    token = re.search(rb'name="csrf" value="([^"]+)"', response.data)[1].decode()
    return client.post(page, data={**fields, "csrf": token}, follow_redirects=True)


desk = app.test_client()
check("Unauthenticated catalogue redirects to login", desk.get("/").location == "/login")
check("Invalid sign-in shows error",
      b"Check the staff username" in post(desk, "/login", user="lib_desk", password="invalid").data)
check("Librarian signs into live database",
      b"Librarian" in post(desk, "/login", user="lib_desk", password=os.environ["LIBRARY_DESK_PASSWORD"]).data)
catalogue = desk.get("/?q=Test+Author+One")
check("Author search links directly to book details",
      re.search(rb'<a href="/books/\d+">Test Book Alpha</a>', catalogue.data))
book_url = re.search(rb'<a href="(/books/\d+)">Test Book Alpha', catalogue.data)[1].decode()
check("Copy barcode links to circulation", b"/circulation?barcode=TEST-0001" in desk.get(book_url).data)
check("Barcode is populated on circulation form",
      b'value="TEST-0001"' in desk.get("/circulation?barcode=TEST-0001").data)
passed = post(desk, "/borrowers/new", full_name="Web Test Reader", email="web-test@example.invalid", phone="")
check("Librarian registers a borrower", b"saved." in passed.data)
listing = desk.get("/borrowers?q=Web+Test+Reader")
match = re.search(rb'<a href="/borrowers/(\d+)">Web Test Reader</a>', listing.data)
check("Borrower search links to edit page", match)
borrower = match[1].decode()
checkout = dict(action="checkout", barcode="TEST-0001", borrower_id=borrower)
check("Checkout displays due date", b"recorded. Due" in post(desk, "/circulation", **checkout).data)
check("Duplicate checkout is rejected", b"not available" in post(desk, "/circulation", **checkout).data)
copy_return = dict(action="return", barcode="TEST-0001")
check("Return displays days late", b"Return recorded. Days late: 0" in post(desk, "/circulation", **copy_return).data)
check("Duplicate return is rejected", b"not on loan" in post(desk, "/circulation", **copy_return).data)
with connect("lib_admin", os.environ["LIBRARY_ADMIN_PASSWORD"]) as connection:
    with connection.cursor() as cursor:
        cursor.execute("SELECT COUNT(*) FROM return_log r JOIN loan l USING (loan_id) WHERE l.borrower_id = %s", (borrower,))
        check("Web return records one database audit row", cursor.fetchone() == (1,))
        cursor.execute("SELECT processed_by FROM return_log r JOIN loan l USING (loan_id) WHERE l.borrower_id = %s", (borrower,))
        check("Audit row names the librarian account", cursor.fetchone() == ("lib_desk",))
post(desk, "/circulation", **checkout)
check("Copy on loan can be reported lost",
      b"reported lost" in post(desk, "/circulation", action="lost", barcode="TEST-0001").data)
check("Lost copy cannot be lent", b"not available" in post(desk, "/circulation", **checkout).data)
with connect("lib_admin", os.environ["LIBRARY_ADMIN_PASSWORD"]) as connection:
    with connection.cursor() as cursor:
        cursor.execute("SELECT outcome FROM return_log r JOIN loan l USING (loan_id) WHERE l.borrower_id = %s ORDER BY log_id DESC LIMIT 1", (borrower,))
        check("Lost report is logged with outcome Lost", cursor.fetchone() == ("Lost",))
check("Analytics page renders demand lists",
      b"Most borrowed books" in desk.get("/analytics").data and b"Test Book Alpha" in desk.get("/analytics").data)
check("Overdue page renders", b"Overdue loans" in desk.get("/overdue").data)
for period, total_label in (
    ("daily", b"Loans month to date"),
    ("monthly", b"Loans year to date"),
    ("annual", b"Loans to date"),
):
    response = desk.get(f"/reports/{period}")
    check(f"{period.capitalize()} report renders actual rows", response.status_code == 200 and b"<tbody>" in response.data)
    check(f"{period.capitalize()} report shows its running total", total_label in response.data)
check("Librarian cannot open admin settings", desk.get("/admin/settings").status_code == 403)
check("Librarian cannot open catalogue management", desk.get("/admin/catalogue/books").status_code == 403)
admin = app.test_client()
check("Administrator signs in",
      b"Administrator" in post(admin, "/login", user="lib_admin", password=os.environ["LIBRARY_ADMIN_PASSWORD"]).data)
for entity in ("books", "authors", "copies"):
    check(f"Admin can open {entity} management", admin.get(f"/admin/catalogue/{entity}").status_code == 200)
check("Admin can save settings",
      b"Settings saved." in post(admin, "/admin/settings", library_name="Demo Library",
                                 loan_period_days="14", max_open_loans="5",
                                 block_overdue_borrowers="1").data)
