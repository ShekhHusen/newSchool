# Accountant guide

Practise on the development project as `accountant@demo.school` ([README](README.md)).

## Every day

1. **Fee collection** — Money In > Fee Collection: type the student number or name → the
   open dues show, oldest first → amount (and discount with a reason, if any) → **Save
   receipt** → confirm. The A4 receipt opens (1 or 2 copies per sheet, Administration >
   Settings). Pressing Save twice never makes two receipts.
2. **Money from anyone else** (donations, rent, other income) — Money In > Journal
   Receipts → the A4 journal receipt opens after saving.
3. **Expenses** — Money Out > Payments and Expenses (head, amount, cash or bank, bill no.).
   Suppliers: Money Out > Purchases (bills) and Supplier Payments.
4. **Sales to students** (uniform, books) — Money In > Sales.
5. **Day Book** — Compliance > Reports > Day Book (today): check the receipts, payments,
   cash and each bank. **Count the cash**, then **Close the day** with the counted amount
   (a difference needs a note). A closed day takes no new cash or bank entries; only the
   Owner can reopen it.
6. **Parallel run month only** — Administration > Parallel Run: enter the old software's
   figures for the day ([PARALLEL-RUN.md](../PARALLEL-RUN.md)).

## A mistake

- Wrong receipt or voucher: open its register → **Reverse** → reason. The number stays
  (shown REVERSED); enter it again correctly.
- Wrong amount on a due or a ledger: Money In > Reverse and Adjust → **Adjust** with a
  reason. If the Owner turned on approvals, it waits for the Owner.
- Back-dated entry: allowed with a reason (unless that day is closed).

## Month end

1. **Dues** — Generation > Dues: the BS month, all classes, due date → **Generate dues**
   (running it twice adds nothing) → **Generate bills** → **Print all bills**.
2. **Salary** — mark Employee Attendance for the month (Academics > Employee Attendance),
   then Generation > Salary Runs → **Calculate draft** → check → **Verify** (posts the
   salary) → **Pay** / **Pay all** → payslips.
3. **Reports** — Compliance > Reports: Trial balance (difference must be Rs. 0.00; the
   Reconciliation checks must be OK), Income and expense, Outstanding.
4. **Reminders** — Money In > Collection Reminders: the students who owe, message or SMS.

## Practice tasks (development project)

- [ ] Collect a fee of Rs. 3,000 for a demo student; print the receipt.
- [ ] Record a donation of Rs. 10,000 (Journal Receipts) and an electricity bill of Rs. 2,500 by bank.
- [ ] Reverse one receipt with a reason; find it in the Day Book.
- [ ] Close today's Day Book with the counted cash.
- [ ] Generate dues and bills for this month for one class; print all bills.
- [ ] Calculate, verify and pay last month's salary for one employee; print the payslip.
- [ ] Open the Trial balance: difference Rs. 0.00, reconciliation OK.
