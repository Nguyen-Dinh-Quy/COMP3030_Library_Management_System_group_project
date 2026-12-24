"""Check that the web app can use library_db, for the start scripts.

Exit codes:
  0  ready
  2  the database is missing, out of date or empty: run the setup
  3  MySQL cannot be reached: start the MySQL server first
"""

import os
import sys

from mysql.connector import Error

from app.repositories.connection import connect

NEEDS_SETUP, NOT_RUNNING = 2, 3


def main():
    user = os.environ.get("LIBRARY_DESK_USER", "lib_desk")
    password = os.environ.get("LIBRARY_DESK_PASSWORD")
    try:
        with connect(user, password) as db, db.cursor() as cursor:
            # A column added for the peer review: missing means an old build.
            cursor.execute(
                "SELECT COUNT(*) FROM information_schema.columns"
                " WHERE table_schema = DATABASE() AND table_name = 'loan'"
                " AND column_name = 'closed_as'")
            current = cursor.fetchone()[0] == 1
            cursor.execute("SELECT COUNT(*) FROM book")
            books = cursor.fetchone()[0]
    except Error as exc:
        if exc.errno in (1044, 1045, 1049, 1146):
            print("The library database or its staff accounts do not exist yet.")
            return NEEDS_SETUP
        print(f"Cannot reach MySQL (error {exc.errno}). Start the MySQL server and try again.")
        return NOT_RUNNING
    if not current:
        print("The library database was built from older SQL scripts and must be rebuilt.")
        return NEEDS_SETUP
    if books == 0:
        print("The library database is empty: no books have been imported.")
        return NEEDS_SETUP
    return 0


if __name__ == "__main__":
    sys.exit(main())
