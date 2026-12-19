"""Create demo copies, synthetic borrowers and roughly one year of circulation."""

import argparse
from datetime import timedelta
from random import Random

from faker import Faker

from scripts.common import seed_transaction


def history(copies, borrowers, today, period, ceiling, rng):
    first_day = today - timedelta(days=365)
    available_on = dict.fromkeys(copies, first_day)
    active_until = {borrower: [] for borrower in borrowers}
    for offset in range(366):
        day = first_day + timedelta(days=offset)
        for _ in range(rng.randint(0, 6)):
            eligible_copies = [copy for copy, free in available_on.items()
                               if free is not None and free <= day]
            eligible_people = [person for person, dates in active_until.items()
                               if sum(end is None or end > day for end in dates) < ceiling]
            if not eligible_copies or not eligible_people:
                break
            copy, borrower = rng.choice(eligible_copies), rng.choice(eligible_people)
            due = day + timedelta(days=period)
            planned_return = day + timedelta(days=rng.randint(1, min(period + 12, 60)))
            returned = planned_return if planned_return <= today else None
            available_on[copy] = returned
            active_until[borrower].append(returned)
            yield copy, borrower, day, due, returned


def seed(number, seed):
    rng = Random(seed)
    fake = Faker("en_US")
    fake.seed_instance(seed)
    with seed_transaction() as cursor:
        cursor.execute("SELECT borrower_id FROM borrower WHERE email = 'demo-0001@example.invalid'")
        if cursor.fetchone():
            return None
        cursor.execute("SELECT book_id FROM book ORDER BY book_id")
        books = [row[0] for row in cursor.fetchall()]
        if not books:
            raise RuntimeError("Populate the catalogue using scripts.seed_books first.")
        cursor.execute("SELECT CURRENT_DATE")
        today = cursor.fetchone()[0]
        cursor.execute("SELECT setting_key, setting_value FROM setting")
        settings = dict(cursor.fetchall())
        period = int(settings["loan_period_days"])
        ceiling = int(settings["max_open_loans"])
        if not 1 <= period <= 365 or not 1 <= ceiling <= 100:
            raise RuntimeError("Check the loan period and open loan limit before seeding.")

        borrowers = []
        for serial in range(1, number + 1):
            cursor.execute(
                "INSERT INTO borrower (full_name, email, join_date) VALUES (%s, %s, %s)",
                (fake.name(), f"demo-{serial:04d}@example.invalid", today - timedelta(days=400)),
            )
            borrowers.append(cursor.lastrowid)
        copies = []
        for book in books:
            for item in range(1, rng.randint(1, 3) + 1):
                cursor.execute(
                    "INSERT INTO book_copy (book_id, barcode, acquired_date) VALUES (%s, %s, %s)",
                    (book, f"DM-{book:010d}-{item}", today - timedelta(days=370)),
                )
                copies.append(cursor.lastrowid)
        loans = list(history(copies, borrowers, today, period, ceiling, rng))
        cursor.executemany(
            """INSERT INTO loan (copy_id, borrower_id, loan_date, due_date, return_date)
               VALUES (%s, %s, %s, %s, %s)""",
            loans,
        )
        # One open loan per booked copy. The INSERT trigger logs historical returns.
        cursor.executemany(
            "UPDATE book_copy SET status = 'On Loan' WHERE copy_id = %s",
            [(copy,) for copy, _, _, _, returned in loans if returned is None],
        )
        return len(borrowers), len(copies), len(loans)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--borrowers", type=int, default=80, metavar="COUNT")
    parser.add_argument("--seed", type=int, default=3030)
    args = parser.parse_args()
    if not 1 <= args.borrowers <= 5000:
        parser.error("--borrowers must be between 1 and 5000.")
    result = seed(args.borrowers, args.seed)
    if result is None:
        print("Demo activity already exists. No changes made.")
    else:
        borrowers, copies, loans = result
        print(f"Created {borrowers} synthetic borrowers, {copies} copies, and {loans} loans.")


if __name__ == "__main__":
    main()
