from mysql.connector import Error


PAGED_PROCEDURES = {
    "books": "sp_book_list_page",
    "borrowers": "sp_borrower_list_page",
    "authors": "sp_author_list_page",
    "copies": "sp_copy_list_page",
}
REPORT_VIEWS = {
    "daily": ("vw_daily_activity", "activity_date"),
    "monthly": ("vw_monthly_activity", "activity_month"),
    "annual": ("vw_annual_activity", "activity_year"),
}


class LibraryError(ValueError):
    pass


class LibraryRepository:
    def __init__(self, db):
        self.db = db

    def query(self, sql, params=()):
        with self.db.cursor(dictionary=True) as cursor:
            cursor.execute(sql, params)
            if cursor.with_rows:
                return cursor.fetchall()

    def procedure(self, name, *args):
        """Names are constants from our code. The connector binds all values."""
        try:
            with self.db.cursor() as cursor:
                outputs = cursor.callproc(name, args)
                rows = [
                    dict(zip(result.column_names, row))
                    for result in cursor.stored_results()
                    for row in result.fetchall()
                ]
            return outputs, rows
        except Error as exc:
            if exc.sqlstate == "45000":
                raise LibraryError(exc.msg) from exc
            if exc.errno == 1062:
                raise LibraryError("A record with that unique value already exists.") from exc
            if exc.errno in (1451, 1452):
                raise LibraryError("A related record is missing or still depends on this record.") from exc
            if exc.errno in (1264, 1406, 3819):
                raise LibraryError("One or more values do not meet the database rules.") from exc
            raise

    def page(self, entity, number, size, filter_value=None):
        _, rows = self.procedure(PAGED_PROCEDURES[entity], number, size, filter_value)
        return rows, rows[0]["total_rows"] if rows else 0

    def copy_id(self, barcode):
        rows = self.query("SELECT copy_id FROM book_copy WHERE barcode = %s", (barcode,))
        if not rows:
            raise LibraryError("Copy barcode not found.")
        return rows[0]["copy_id"]

    def checkout(self, barcode, borrower_id):
        outputs, _ = self.procedure("sp_checkout_copy", self.copy_id(barcode), borrower_id, 0)
        _, rows = self.procedure("sp_loan_get_by_id", outputs[2])
        return rows[0]

    def return_copy(self, barcode):
        outputs, _ = self.procedure("sp_return_copy", self.copy_id(barcode), 0)
        return outputs[1]

    def report_lost(self, barcode):
        self.procedure("sp_report_copy_lost", self.copy_id(barcode))

    def overdue(self):
        return self.query("SELECT * FROM vw_overdue_loans ORDER BY due_date, loan_id")

    def analytics(self, limit=10):
        demand = "SELECT * FROM vw_book_demand"
        return {
            "most_borrowed": self.query(
                f"{demand} WHERE loans_last_90_days > 0"
                " ORDER BY loans_last_90_days DESC, loans_all_time DESC, title LIMIT %s", (limit,)),
            "low_availability": self.query(
                f"{demand} WHERE utilisation_90d_pct > 0"
                " ORDER BY utilisation_90d_pct DESC, title LIMIT %s", (limit,)),
            "weekdays": self.query(
                "SELECT weekday, loans FROM vw_weekday_activity ORDER BY weekday_no"),
            "months": self.query(
                "SELECT activity_month, loans FROM vw_monthly_activity"
                " ORDER BY loans DESC, activity_month DESC LIMIT 6"),
        }

    def report(self, period):
        view, date_column = REPORT_VIEWS[period]
        return self.query(f"SELECT * FROM {view} ORDER BY {date_column} DESC")

    def settings(self):
        return {row["setting_key"]: row["setting_value"]
                for row in self.query("SELECT setting_key, setting_value FROM setting")}

    def save_settings(self, values):
        try:
            self.db.start_transaction()
            for key, value in values.items():
                self.query("UPDATE setting SET setting_value = %s WHERE setting_key = %s",
                           (value, key))
            self.db.commit()
        except Error:
            self.db.rollback()
            raise
