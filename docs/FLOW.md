# FLOW

Version 0.1. How data moves: Masters, then Entries, then Ledger, then Reports. Field lists are in `FIELDS.md`.

## 1. The chain

Masters (set up once, change rarely) feed Entries (daily work). Entries post to the Ledger through database functions. Reports only read the Ledger and the entry tables.

| Step | What | Examples |
|---|---|---|
| Masters | People, structure, fees, money heads | School, years, number series, classes, subjects, students, guardians, employees, founders, fee heads and structures, fee plans, concessions, attendance types, suppliers, items, routes and stops, holidays, grading, income and expense heads, banks |
| Entries | Daily and periodic transactions | Admission, attendance, leave, dues, bills, student receipt, journal receipt, voucher, purchase, supplier payment, sale, advance, salary run, exams, marks, results, certificates, messages |
| Ledger | Double-entry postings, integer paisa | Cash, banks, Student Receivable, Fee Income, Supplier Payable, Salary Payable, Stock, founders |
| Reports | Read only, paged, open on Today | Day Book, student and employee ledger, outstanding, registers, trial balance, attendance, salary sheet, results |

## 2. Money flow

1. Admission sets the student fee plan, concessions and optional transport stop.
2. Month end: Accountant generates dues (Dr Student Receivable, Cr Fee Income), then Generate bills and Print all.
3. Student receipt (Dr Cash or Bank, Cr Student Receivable) with a number from its series; Day Book updates at once.
4. Purchase (Dr Stock, Cr Supplier Payable); supplier payment against a purchase or on account (Dr Supplier Payable, Cr Cash or Bank).
5. Sale to a student adds to dues; other sales go to cash or bank.
6. Salary run from attendance: verified, credited to each employee on the last day of the month; payment later.
7. Day closing locks cash and bank for the day; corrections are reverse or adjust with a reason.

## 3. Academic flow

Subjects and class subjects, then exams with weightage, then marks by teachers, then verify and publish results, then report cards and certificates, then year-end promotion.

## 4. Every screen follows the same rules

- Configure button decides which optional fields show (D-045).
- Lists are server-paged; reports open on Today with presets (D-046, D-047).
- Create, edit, delete, reverse and run actions ask for confirmation; every change is audited.
- No screen without its backend, ledger effect and report.
