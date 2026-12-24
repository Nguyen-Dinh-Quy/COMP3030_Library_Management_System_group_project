#!/usr/bin/env bash
# Start the Library Management System on macOS.
#   Double-click this file in Finder, or in Terminal:
#     ./start-mac.command           start the app (offers setup if needed)
#     ./start-mac.command --setup   rebuild the database and demo data first
# Defaults can be overridden with the LIBRARY_* environment variables
# described in README.md (for example LIBRARY_DESK_PASSWORD).

set -uo pipefail
cd "$(dirname "$0")" || exit 1

fail() { printf '\n\033[31m%s\033[0m\n' "$1"; exit 1; }
step() { printf '\n\033[36m== %s\033[0m\n' "$1"; }

SETUP=0
[ "${1:-}" = "--setup" ] && SETUP=1

# ---------------------------------------------------------------
# 1. Python 3.11+ and the project's virtual environment
# ---------------------------------------------------------------
VENV_PY=".venv/bin/python"
if [ ! -x "$VENV_PY" ]; then
    step "First run: creating the Python environment (.venv)"
    command -v python3 >/dev/null 2>&1 \
        && python3 -c 'import sys; sys.exit(sys.version_info < (3, 11))' \
        || fail "Python 3.11 or newer was not found. Install it from https://www.python.org/downloads/ and run this again."
    python3 -m venv .venv || fail "Creating the Python environment failed."
fi

if ! cmp -s requirements.txt .venv/requirements.installed; then
    step "Installing the Python packages"
    "$VENV_PY" -m pip install --disable-pip-version-check -q -r requirements.txt \
        || fail "Installing the packages failed. Check your internet connection and try again."
    cp requirements.txt .venv/requirements.installed
fi

# ---------------------------------------------------------------
# 2. Settings. Demo passwords match database/05_roles.sql.
#    Port 5001: macOS uses 5000 for AirPlay Receiver.
# ---------------------------------------------------------------
export LIBRARY_ADMIN_PASSWORD="${LIBRARY_ADMIN_PASSWORD:-ChangeMe_Admin_123!}"
export LIBRARY_DESK_PASSWORD="${LIBRARY_DESK_PASSWORD:-ChangeMe_Desk_123!}"
export LIBRARY_SECRET_KEY="${LIBRARY_SECRET_KEY:-$("$VENV_PY" -c 'import secrets; print(secrets.token_urlsafe(32))')}"
PORT="${LIBRARY_PORT:-5001}"
URL="http://127.0.0.1:$PORT"

# ---------------------------------------------------------------
# 3. Database: build and seed it when asked or when needed
# ---------------------------------------------------------------
find_mysql() {
    for candidate in "$(command -v mysql 2>/dev/null)" /usr/local/mysql/bin/mysql \
                     /opt/homebrew/bin/mysql /usr/local/bin/mysql; do
        [ -n "$candidate" ] && [ -x "$candidate" ] && { echo "$candidate"; return; }
    done
}

run_setup() {
    printf '\n\033[33m%s\033[0m\n' "Setup DELETES the library_db database (if it exists), rebuilds it and loads demo data."
    read -r -p "Type YES to continue: " answer
    [ "$answer" = "YES" ] || fail "Setup cancelled. Nothing was changed."

    MYSQL="$(find_mysql)"
    [ -n "$MYSQL" ] || fail "The MySQL client (mysql) was not found. Install MySQL 8.0 (for example: brew install mysql) and try again."

    step "Building the database. Enter the MySQL root password when asked."
    "$MYSQL" -h "${LIBRARY_DB_HOST:-127.0.0.1}" -P "${LIBRARY_DB_PORT:-3306}" -u root -p \
        -e "source database/build_all.sql" \
        || fail "Building the database failed (see the message above). Check the root password and that MySQL is running."

    step "Importing books from Open Library (needs internet)"
    "$VENV_PY" -m scripts.seed_books --query "subject:computer_science" --limit 30 \
        || fail "Importing books failed. Check your internet connection, then run: ./start-mac.command --setup"

    step "Creating demo borrowers, copies and a year of loans"
    "$VENV_PY" -m scripts.seed_activity --borrowers 80 \
        || fail "Creating demo activity failed (see the message above)."
}

[ "$SETUP" = 1 ] && run_setup

step "Checking the database"
"$VENV_PY" -m scripts.check_database
status=$?
if [ "$status" = 2 ] && [ "$SETUP" = 0 ]; then
    read -r -p "Set up the database now? [y/N] " answer
    case "$answer" in
        [Yy]*) run_setup; "$VENV_PY" -m scripts.check_database; status=$? ;;
        *) fail "The app needs the database. Run start-mac.command again when ready." ;;
    esac
fi
[ "$status" = 0 ] || fail "The database is not ready (see the message above)."

# ---------------------------------------------------------------
# 4. Start the web app and open the browser once it answers
# ---------------------------------------------------------------
step "Starting the app at $URL"
echo "Librarian: lib_desk   Admin: lib_admin   (passwords as set in MySQL)"
echo "Keep this window open while you use the app. Press Ctrl+C to stop."

[ "${LIBRARY_NO_BROWSER:-0}" = 1 ] || (
    for _ in $(seq 1 40); do
        if curl -s -o /dev/null "$URL/login"; then open "$URL"; exit 0; fi
        sleep 0.5
    done
) &

exec "$VENV_PY" -m flask --app app run --port "$PORT"
