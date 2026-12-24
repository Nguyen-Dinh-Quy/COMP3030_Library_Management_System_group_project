import secrets
from functools import wraps

from flask import (Blueprint, abort, current_app, flash, g, redirect,
                   render_template, request, session, url_for)
from mysql.connector import Error

from app.repositories.connection import connect
from app.repositories.library import LibraryError, LibraryRepository, REPORT_VIEWS
from app.services.library import LibraryService, integer


web = Blueprint("web", __name__)
PAGE_SIZE = 25
CATALOGUE = ("books", "authors", "copies")


def staff_only(admin=False):
    def decorator(handler):
        @wraps(handler)
        def wrapped(*args, **kwargs):
            role = session.get("role")
            if role not in current_app.config["STAFF"]:
                return redirect(url_for("web.login"))
            if admin and role != "admin":
                abort(403)
            return handler(*args, **kwargs)
        return wrapped
    return decorator


def repository():
    if "db" not in g:
        g.db = connect(*current_app.config["STAFF"][session["role"]])
    return LibraryRepository(g.db)


def form_result(operation, message, endpoint, **params):
    try:
        result = operation()
        flash(message(result) if callable(message) else message, "success")
    except LibraryError as exc:
        flash(str(exc), "error")
    return redirect(url_for(endpoint, **params), 303)


def paged(repo, entity, filter_value):
    page = request.args.get("page", 1, type=int)
    page = min(max(page, 1), 1_000_000)
    rows, total = repo.page(entity, page, PAGE_SIZE, filter_value)
    return rows, page, page * PAGE_SIZE < total


@web.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        user = request.form.get("user", "").strip()
        password = request.form.get("password", "")
        for role, (configured_user, configured_password) in current_app.config["STAFF"].items():
            if user != configured_user or not configured_password:
                continue
            if not secrets.compare_digest(password.encode(), configured_password.encode()):
                continue
            try:
                with connect(user, password):
                    pass
            except Error as exc:
                if exc.errno != 1045:
                    raise
                break
            session.clear()
            session["role"] = role
            return redirect(url_for("web.catalogue"), 303)
        flash("Check the staff username and password.", "error")
    return render_template("login.html")


@web.post("/logout")
@staff_only()
def logout():
    session.clear()
    return redirect(url_for("web.login"), 303)


@web.get("/")
@staff_only()
def catalogue():
    search = request.args.get("q", "").strip()[:255]
    rows, page, next_page = paged(repository(), "books", search or None)
    return render_template("listing.html", title="Catalogue", rows=rows, page=page,
                           next_page=next_page, q=search, borrower_list=False)


@web.get("/books/<int:book_id>")
@staff_only()
def book(book_id):
    repo = repository()
    _, rows = repo.procedure("sp_book_get_by_id", book_id)
    if not rows:
        abort(404)
    copies, page, next_page = paged(repo, "copies", book_id)
    return render_template("book.html", book=rows[0], rows=copies,
                           page=page, next_page=next_page)


@web.get("/borrowers")
@staff_only()
def borrowers():
    search = request.args.get("q", "").strip()[:255]
    rows, page, next_page = paged(repository(), "borrowers", search or None)
    return render_template("listing.html", title="Borrowers", rows=rows, page=page,
                           next_page=next_page, q=search, borrower_list=True)


@web.route("/borrowers/new", methods=["GET", "POST"])
@web.route("/borrowers/<int:borrower_id>", methods=["GET", "POST"])
@staff_only()
def borrower(borrower_id=None):
    repo = repository()
    record = None
    if borrower_id is not None:
        _, rows = repo.procedure("sp_borrower_get_by_id", borrower_id)
        if not rows:
            abort(404)
        record = rows[0]
    if request.method == "POST":
        return form_result(lambda: LibraryService(repo).save_borrower(request.form, borrower_id),
                           lambda value: f"Borrower {value} saved.", "web.borrowers")
    return render_template("borrower.html", record=record)


@web.route("/circulation", methods=["GET", "POST"])
@staff_only()
def circulation():
    if request.method == "POST":
        service = LibraryService(repository())
        action = request.form.get("action")
        if action == "checkout":
            return form_result(lambda: service.checkout(request.form),
                               lambda loan: f"Loan {loan['loan_id']} recorded. Due {loan['due_date']}.",
                               "web.circulation")
        if action == "return":
            return form_result(lambda: service.return_copy(request.form),
                               lambda days: f"Return recorded. Days late: {days}.",
                               "web.circulation")
        if action == "lost":
            return form_result(lambda: service.report_lost(request.form),
                               "Copy reported lost. Its loan is closed.",
                               "web.circulation")
        abort(400)
    return render_template("circulation.html", barcode=request.args.get("barcode", "")[:20])


@web.get("/overdue")
@staff_only()
def overdue():
    return render_template("report.html", title="Overdue loans", rows=repository().overdue())


@web.get("/analytics")
@staff_only()
def analytics():
    return render_template("analytics.html", **repository().analytics())


@web.get("/reports")
@web.get("/reports/<period>")
@staff_only()
def reports(period="monthly"):
    if period not in REPORT_VIEWS:
        abort(404)
    return render_template("report.html", title=f"{period.capitalize()} activity",
                           rows=repository().report(period), period=period, periods=REPORT_VIEWS)


@web.route("/admin/catalogue/<entity>", methods=["GET", "POST"])
@staff_only(admin=True)
def manage(entity):
    if entity not in CATALOGUE:
        abort(404)
    repo = repository()
    if request.method == "POST":
        action = request.form.get("action")
        service = LibraryService(repo)
        if entity == "books" and action in ("add", "remove"):
            return form_result(lambda: service.change_author_link(request.form),
                               "Book byline updated.", "web.manage", entity=entity)
        if action not in ("insert", "update", "delete"):
            abort(400)
        return form_result(lambda: service.save_catalogue(entity, action, request.form),
                           "Catalogue updated.", "web.manage", entity=entity)
    rows, page, next_page = paged(repo, entity, None)
    return render_template("manage.html", entity=entity, rows=rows, page=page, next_page=next_page)


@web.post("/admin/borrowers/delete")
@staff_only(admin=True)
def delete_borrower():
    return form_result(
        lambda: repository().procedure("sp_borrower_delete",
                                       integer(request.form.get("id"), "Borrower ID")),
        "Borrower deleted.", "web.borrowers",
    )


@web.route("/admin/settings", methods=["GET", "POST"])
@staff_only(admin=True)
def settings():
    repo = repository()
    if request.method == "POST":
        return form_result(lambda: LibraryService(repo).save_settings(request.form),
                           "Settings saved.", "web.settings")
    return render_template("settings.html", settings=repo.settings())
