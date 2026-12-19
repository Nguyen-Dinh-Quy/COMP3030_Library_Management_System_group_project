"""Import a small catalogue of real ISBN-bearing books from Open Library."""

import argparse
import json
import os
from pathlib import Path

import requests

from app.services.library import isbn_valid, normalize_isbn
from scripts.common import seed_transaction


FIELDS = "title,isbn,author_name,author_key,first_publish_year"


def fetch_books(query, limit):
    headers = {"User-Agent": os.environ.get("LIBRARY_OPEN_LIBRARY_AGENT",
                                             "VinUni-COMP3030-Library-Demo/1.0")}
    with requests.Session() as session:
        response = session.get(
            "https://openlibrary.org/search.json", headers=headers, timeout=(5, 25),
            params={"q": query, "fields": FIELDS, "limit": min(100, limit * 2)},
        )
        response.raise_for_status()
        return response.json()["docs"]


def catalogue_records(docs, limit):
    seen = set()
    for doc in docs:
        title = (doc.get("title") or "").strip()
        if not title:
            continue
        isbns = [normalize_isbn(raw) for raw in doc.get("isbn") or []]
        valid = sorted({isbn for isbn in isbns if isbn_valid(isbn)},
                       key=lambda isbn: (-len(isbn), isbn))
        if not valid or valid[0] in seen:
            continue
        isbn = valid[0]
        seen.add(isbn)
        year = doc.get("first_publish_year")
        if type(year) is not int or not 0 <= year <= 2100:
            year = None
        keys = doc.get("author_key") or []
        authors = []
        seen_authors = set()
        # Use names without keys if the API did not return aligned arrays.
        names = doc.get("author_name") or []
        for index, raw in enumerate(names[:255]):
            name = raw.strip()[:255]
            key = keys[index] if len(keys) == len(names) else None
            identity = ("key", key) if key else ("name", name.casefold())
            if name and identity not in seen_authors:
                authors.append((identity, name))
                seen_authors.add(identity)
        yield isbn, title[:500], year, authors
        if len(seen) >= limit:
            return


def import_books(records):
    imported = skipped = 0
    author_ids = {}
    with seed_transaction() as cursor:
        for isbn, title, year, authors in records:
            cursor.execute("SELECT book_id FROM book WHERE isbn = %s", (isbn,))
            if cursor.fetchone():
                skipped += 1
                continue
            cursor.execute("INSERT INTO book (isbn, title, publication_year) VALUES (%s, %s, %s)",
                           (isbn, title, year))
            book_id = cursor.lastrowid
            for position, (identity, name) in enumerate(authors, start=1):
                if identity not in author_ids:
                    cursor.execute("INSERT INTO author (full_name) VALUES (%s)", (name,))
                    author_ids[identity] = cursor.lastrowid
                cursor.execute(
                    "INSERT INTO book_author (book_id, author_id, author_order) VALUES (%s, %s, %s)",
                    (book_id, author_ids[identity], position),
                )
            imported += 1
    return imported, skipped


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--query", default="subject:computer_science")
    parser.add_argument("--limit", type=int, choices=range(1, 101), default=30,
                        metavar="1-100")
    parser.add_argument("--json", type=Path, help="Use a saved Open Library search response.")
    options = parser.parse_args()
    docs = (json.loads(options.json.read_text(encoding="utf-8"))["docs"] if options.json
            else fetch_books(options.query, options.limit))
    records = list(catalogue_records(docs, options.limit))
    if not records:
        parser.error("No results had a title and valid ISBN. Try another search.")
    imported, skipped = import_books(records)
    print(f"Imported {imported} books; skipped {skipped} existing ISBNs.")


if __name__ == "__main__":
    main()
