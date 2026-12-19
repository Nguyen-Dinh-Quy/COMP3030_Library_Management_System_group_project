import os
import secrets

from flask import Flask, abort, g, render_template, request, session
from mysql.connector import Error

from app.routes.web import web


def create_app(config=None):
    app = Flask(__name__)
    app.config.update(
        SECRET_KEY=os.environ.get("LIBRARY_SECRET_KEY"),
        SESSION_COOKIE_HTTPONLY=True,
        SESSION_COOKIE_SAMESITE="Lax",
        SESSION_COOKIE_SECURE=os.environ.get("LIBRARY_SECURE_COOKIE") == "1",
        STAFF={
            "desk": (os.environ.get("LIBRARY_DESK_USER", "lib_desk"),
                     os.environ.get("LIBRARY_DESK_PASSWORD")),
            "admin": (os.environ.get("LIBRARY_ADMIN_USER", "lib_admin"),
                      os.environ.get("LIBRARY_ADMIN_PASSWORD")),
        },
    )
    if config:
        app.config.update(config)
    if not app.secret_key:
        raise RuntimeError("Set LIBRARY_SECRET_KEY to a strong random value.")
    app.register_blueprint(web)

    @app.context_processor
    def csrf_context():
        # Only create a token for pages which render a form.
        def csrf_token():
            if "csrf" not in session:
                session["csrf"] = secrets.token_urlsafe(32)
            return session["csrf"]
        return {"csrf_token": csrf_token}

    @app.before_request
    def verify_form_token():
        if request.method == "POST":
            expected = session.get("csrf")
            supplied = request.form.get("csrf", "")
            if not expected or not secrets.compare_digest(expected.encode(), supplied.encode()):
                abort(400, "Invalid form token. Reload the page and try again.")

    @app.teardown_appcontext
    def close_connection(_error):
        db = g.pop("db", None)
        if db is not None:
            db.close()

    @app.errorhandler(Error)
    def handle_db_error(error):
        app.logger.error("Database operation failed (error %s).", error.errno)
        return render_template("problem.html"), 503

    return app
