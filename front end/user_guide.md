# Staff user guide

Launch the demo with the setup and seed steps in the [README](../README.md#run-the-flask-demo), then open `http://127.0.0.1:5000`. Sign in with the configured librarian or administrator account. The role appears beside the application name.

## Find a book and a borrower

1. Open **Catalogue** and search by title, author or ISBN. Select the book title to see its physical copies. Select a copy barcode to open **Circulation** with the barcode filled in.
2. Open **Borrowers** and search by name or email. Note the borrower's ID. Select their name to view or edit the record. To create one, select **Register borrower**, enter their name and email, and save.

## Check out or return a copy

- In **Circulation → Check out a copy**, enter the barcode and borrower ID, then select **Check out**. Read the confirmation and give the borrower the displayed due date. If the copy is out, the borrower is inactive, or the loan limit has been reached, the page reports the error.
- In **Circulation → Return a copy**, enter the barcode and select **Record return**. The page displays the days late. A successful return makes the copy available again and creates an audit entry.

## Review activity

- **Overdue** shows open loans past their due date. Use the borrower link to check the associated record.
- **Reports** opens monthly activity by default. Use **Daily**, **Monthly** or **Annual** to change the reporting period.

## Administrator tasks

- In **Manage catalogue**, select **Books**, **Authors** or **Copies**. Use the displayed record ID for edits or deletions. Under **Books**, use **Manage book authors** to add or remove a byline link.
- Delete a borrower from their edit page if the database allows it. For a borrower with loan history, clear **Active member** and save to prevent future checkouts.
- In **Settings**, update the library name, loan period and maximum open loans. Staff accounts themselves are managed in MySQL.
- Use **Sign out** when you finish at a shared desk.

## Suggested demonstration sequence

1. As librarian, find an available copy and a synthetic borrower. Check out the copy and show the due date and its new status.
2. Try a second checkout for the same copy. Show the rejection, then return it and verify availability again.
3. Open **Overdue** and switch across the three report periods. Explain how the return trigger and report views supply the database evidence.
4. Sign in as administrator. Show a catalogue change and the configurable loan policy. Use disposable demo records for edits and deletions.
