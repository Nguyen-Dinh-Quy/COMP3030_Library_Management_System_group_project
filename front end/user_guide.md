# Staff user guide

## Start the app and sign in

1. Double-click `start-windows.bat` on Windows or `start-mac.command` on macOS. The first time, the script offers to build the database and load demo data (see [Quick start](../README.md#quick-start)). The browser opens at `http://127.0.0.1:5000` on Windows or `http://127.0.0.1:5001` on macOS. Keep the script's window open while you use the app; close it to stop the app.
2. Sign in with a staff account. The role appears beside the application name.

| Role | Username | Demo password |
| --- | --- | --- |
| Librarian | `lib_desk` | `ChangeMe_Desk_123!` |
| Administrator | `lib_admin` | `ChangeMe_Admin_123!` |

The app has no registration page because only staff use it. Borrowers do not sign in; librarians register them (see below). Staff accounts are MySQL accounts set up with the database, and signing in for the first time does not create one. To change a password, follow [Staff accounts and passwords](../README.md#staff-accounts-and-passwords).

## Find a book and a borrower

1. Open **Catalogue** and search by title, author or ISBN. Select the book title to see its physical copies. Select a copy barcode to open **Circulation** with the barcode filled in.
2. Open **Borrowers** and search by name or email. Note the borrower's ID. Select their name to view or edit the record. To create one, select **Register borrower**, enter their name and email, and save.

## Check out or return a copy

- In **Circulation → Check out a copy**, enter the barcode and borrower ID, then select **Check out**. Read the confirmation and give the borrower the displayed due date. If the copy is out, the borrower is inactive, or the loan limit has been reached, the page reports the error.
- In **Circulation → Return a copy**, enter the barcode and select **Record return**. The page displays the days late. A successful return makes the copy available again and creates an audit entry.
- If a borrower reports that a copy on loan is lost, use **Circulation → Report a copy lost**. Enter the barcode and select **Report lost**. The loan is closed as lost rather than returned, and the copy is marked **Lost** so it cannot be lent again. The page reports an error if the copy is not on loan.
- By default a borrower with an overdue loan cannot borrow more until it is returned. An administrator can change this rule in **Settings**.
- Every checkout, return and lost report records the staff account that processed it.

## Review activity

- **Overdue** shows open loans past their due date. Use the borrower link to check the associated record.
- **Reports** opens monthly activity by default. Use **Daily**, **Monthly** or **Annual** to change the reporting period. Lost copies are counted separately from returns.
- **Analytics** shows the most borrowed books and the books with low availability over the last 90 days, loans by day of the week, and the busiest months. Use it to decide which titles need more copies and when the desk needs more staff.

## Administrator tasks

- In **Manage catalogue**, select **Books**, **Authors** or **Copies**. Use the displayed record ID for edits or deletions. Under **Books**, use **Manage book authors** to add or remove a byline link.
- Delete a borrower from their edit page if the database allows it. For a borrower with loan history, clear **Active member** and save to prevent future checkouts.
- In **Settings**, update the library name, loan period and maximum open loans, and choose whether **Borrowers with overdue loans** *cannot borrow more* (the default) or *can still borrow*. Staff accounts and passwords are managed in MySQL, not in the app.
- Use **Sign out** when you finish at a shared desk.

## Suggested demonstration sequence

1. As librarian, find an available copy and a synthetic borrower. Check out the copy and show the due date and its new status.
2. Try a second checkout for the same copy. Show the rejection, then return it and verify availability again.
3. Check out a copy to a borrower who has an overdue loan and show the rejection. Then check out another copy and report it lost; show that the copy is now **Lost** and that the loan was not counted as a return.
4. Open **Overdue**, **Analytics** and the three report periods. Explain how the return trigger and report views supply the database evidence.
5. Sign in as administrator. Show a catalogue change and the configurable loan policy, including the overdue rule. Use disposable demo records for edits and deletions.
