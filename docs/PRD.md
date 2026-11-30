# PRD — Product Requirements

Version 0.2 · 2026-11-23 · Status: requirements confirmed by the client (answers recorded in §13)

## 1. Problem

The school runs two separate software products, one for students/academics and one for accounts. Students, employees and fees are duplicated, the systems are costly to maintain, and staff re-enter data. Management has no single connected picture of students, money and staff.

## 2. Goal

One system, one login, one set of master data (students, employees, classes, fees), with accounting that updates automatically from daily work. Every feature is complete end to end: screen, API, database, ledger, reports (see D-030).

Success looks like:
- Day Book, receipts and registers match with no re-entry; day-end cash and every bank balance tally.
- Salary is generated from attendance and credited to each employee's account at month end.
- A teacher marks class attendance from a phone in under a minute, even when the internet drops.
- Results, report cards and certificates print correctly on the school's A4 printer.
- The school stops paying for the two old systems after a 1-month parallel run.

## 3. Non-goals (v1)

- Hostel, mess, laundry, outpass, guardian visits, health room: future. Menu items show "Updated soon".
- Minimum attendance percentage for exam eligibility: future.
- Any Nepali language in the system. Everything is English (D-025).
- Online fee gateways, bank/payroll payouts, statutory tax filing, library, biometric devices, GPS bus tracking.

## 4. Users, roles and permissions

Roles: **Owner**, **Manager**, **Accountant**, **Teacher**. The **Principal uses the Manager role**. A user may hold several roles. Founders are people with a money ledger, not necessarily users. A student/guardian portal (OTP, read-only) comes later.

| Capability | Owner | Manager | Accountant | Teacher |
|---|---|---|---|---|
| Users, roles, account access | ✅ | ❌ | ❌ | ❌ |
| School settings and configuration | ✅ | view | ❌ | ❌ |
| Audit trail | ✅ | ❌ | ❌ | ❌ |
| Employees: view | ✅ | ✅ | ✅ | self only |
| Employees: create/edit | ✅ | ✅ | ❌ | ❌ |
| Students: view | ✅ | ✅ | ✅ | own classes |
| Students: admission, edit, TC, re-admission | ✅ | ✅ | ❌ | ❌ |
| Student fee plan and concessions | ✅ | view | ✅ | ❌ |
| **Student attendance: mark** | ✅ | ✅ | view | **own class only** |
| **Employee attendance: mark** | ✅ | ✅ | ✅ | ❌ |
| Attendance types (configure) | ✅ | ❌ | ✅ | ❌ |
| Own attendance report, own salary/account overview | ✅ | ✅ | ✅ | ✅ |
| Leave application: submit (employee own; student by class teacher or office) | ✅ | ✅ | ✅ | ✅ |
| Leave application: approve | ✅ | ✅ | ❌ | ❌ |
| Salary structure, advances, one-time earnings | ✅ | view | ✅ | ❌ |
| Salary run: generate and verify | ✅ | view | ✅ | ❌ |
| Salary payments | ✅ | ❌ | ✅ | ❌ |
| Fee structure, dues generation | ✅ | view | ✅ | ❌ |
| Fee collection, journal receipts, vouchers | ✅ | ❌ | ✅ | ❌ |
| **Reverse / adjust a posted entry (reason required)** | ✅ | ❌ | ✅ | ❌ |
| Day Book | ✅ | view | ✅ | ❌ |
| Day closing | ✅ | ❌ | ✅ | ❌ |
| Ledgers and financial reports | ✅ | view | ✅ | ❌ |
| Suppliers, purchases, inventory, sales | ✅ | view | ✅ | ❌ |
| Exams: configure | ✅ | ✅ | ❌ | ❌ |
| Marks: enter | ✅ | ✅ | ❌ | own subjects |
| Marks: verify, publish results | ✅ | ✅ | ❌ | ❌ |
| Certificates: issue | ✅ | ✅ | ❌ | ❌ |
| Year-end: promotions | ✅ | ✅ | ❌ | ❌ |
| Year-end: fiscal close | ✅ | ❌ | ✅ | ❌ |
| Routine: edit | ✅ | ✅ | ❌ | view own |
| Messages, events: create | ✅ | ✅ | ❌ | ❌ |

"Own class" is the section where the teacher is class teacher. "Own subjects" comes from the class-subject-teacher mapping. A setting "Require Owner approval for reversals and salary runs" exists, default off (D-027).

### 4.1 Menu groups (hostel items show "Updated soon")

- **Overview:** Dashboard, My Attendance, My Account
- **Academics:** Classes, Subjects, Class Routine, Exams and Tests, Marks, Results, Certificates, Attendance, Attendance Register, Leave Applications
- **People:** Students, Employees, Founders, Inactive lists
- **Money In:** Fee Collection, Journal Receipts, Collection Reminders, Sales
- **Money Out:** Payments and Expenses, Purchases, Suppliers, Employees and Salary, Founders and Payments
- **Inventory:** Items, Stock
- **Generation:** Dues, Salary Runs, Year-End
- **Setup:** Classes and Fees, Student Fee Plans, Transport, Local Addresses, Income and Expense Heads, Bank Accounts, Attendance Types, Grading
- **Boarding (Updated soon):** Hostel, Mess and Laundry, Outpass and Guardian Visits, Health Room
- **Communication:** Messages, Events
- **Administration:** Organization, Settings, Account Access
- **Compliance:** Reports, Audit Trail

## 5. Functional requirements

### 5.1 Master data and admission
- FR-1 Fiscal year and academic year run Baisakh 1 to end of Chaitra (BS). Classes, sections, subjects; subject-teacher mapping; class teacher per section.
- FR-2 **Admission form:**
  - Student: date of joining, **student number (unique, permanent, never reused or edited)**, IEMIS code, roll number, class.
  - Personal: birth certificate no., name, gender, date of birth, blood group, province, district, municipality, ward no.
  - Parents: father's name, mother's name, grandfather's name, email, phone, province, district, municipality, ward no., tole, relation with student.
  - Accounts: old ledger name, opening date, opening balance.
  - Added (D-045, switchable via Configure): photo, previous school and class, nationality, day scholar/hostel (hostel shows Updated soon), emergency contact, medical notes, documents-received checklist; **transport route, pickup stop and fee start month**; fee plan lines and concessions; optional admission-fee receipt at admission. Guardian: occupation, alternate phone, emergency contact flag.
- FR-3 Siblings are linked by parents (family group). The family view shows each child and combined dues.
- FR-4 Student status: active or inactive (left with TC, passed out). **Re-admission** reactivates the same student and keeps the same student number; status history is kept.
- FR-5 Employees: code, name, type (permanent, contract, part-time, daily wage), designation, phone, joining date, status, optional login. Optional fields (Configure): photo, date of birth, gender, address, email, qualification, PAN/citizenship no., salary bank account, SSF/PF number, emergency contact, documents. Subjects taught is shown from the class-subject-teacher mapping, not typed.
- FR-6 Founders: ledger of capital in and withdrawals.
- FR-7 CSV import with column mapping and dry-run: students, employees, opening balances.
- FR-8 **Accounts and login.** Every user has a unique username; an email is optional for staff and required for the Owner. The login box accepts the username or the email, plus a password. There is no year choice at login. The Owner creates users, gives roles, deactivates, unlocks and resets passwords.
- FR-9 **Password rules.** A password created or reset by the Owner is temporary: it is shown once, and the user must set their own on the first login before anything else opens. Users with a real email can reset their own password by email link; users without one ask the Owner. Repeated wrong passwords slow down and then lock the account for a short time; the Owner can unlock.
- FR-9a **Owner recovery.** The Owner signs in with two-factor authentication. The school keeps at least two Owner accounts (a warning shows if only one is active); a second Owner can reset the first Owner's two-factor setup. As a last resort the maintainer follows a documented break-glass procedure after confirming identity with the school; it is audited.

### 5.2 Fees and accounts
- FR-10 Fees are **not fixed**. Class fee structures give defaults per fee head per month; every student has an adjustable **fee plan** (amount per head, effective dates, reason).
- FR-11 Optional concessions: discount, scholarship, sibling, staff-child (fixed or percent, per student, never compulsory). Optional late fine (setting).
- FR-12 **Dues are generated at the end of each month** by the Accountant for chosen classes, from each student's plan, concessions and fines, with due date, excluded students and remarks. Running twice never duplicates. After generation one **Generate bills** button makes every student's monthly bill together, and **Print all** prints them (D-052).
- FR-13 Transport fee now (route per student). Hostel and mess fees: future.
- FR-14 **Student receipt** by student number: pick dues, partial or advance payment, discount with reason.
- FR-15 **Journal receipt**: money received from anyone who is not a student, with head and purpose.
- FR-16 Payments and expense records (cash or bank).
- FR-17 Cash plus multiple bank accounts; every receipt and payment names cash or the bank account.
- FR-18 **Day Book and day closing**: the Accountant matches cash in hand and each bank balance at day end; a closed day is locked for **cash and bank movements** (Owner can reopen). Entries that do not touch cash or bank, such as a purchase on credit, can still be dated into that day while the fiscal year is open.
- FR-19 **Corrections by the Accountant:** reverse or adjust with a reason. The original stays visible as reversed. Nothing is deleted.
- FR-20 Opening balances: students (old ledger name, opening date, amount), employees, suppliers, cash, banks.
- FR-21 Collection reminders: outstanding list by class and amount with message text.
- FR-22 **Number series (custom, D-048):** every series (student number, student receipt, journal receipt, voucher, purchase, sale, bill, certificates) is designed by the school: type (auto, numeric, alphanumeric), prefix, suffix, body length, total length, start and end number, valid from/to dates. Numbering continues from the old software through the start number. A value can only go upward, never at or below a number already used. Each change is audited.

### 5.3 Inventory, purchases and sales
- FR-30 Items such as books, t-shirt, tie, belt, jacket; category; optional size variants; opening stock; stock ledger per item.
- FR-31 Purchases from suppliers increase stock and supplier payable; supplier payments.
- FR-32 Sales to a student (on account, added to dues; or cash/bank) or to others (cash/bank). Stock reduces and the ledger posts.
- FR-33 Stock adjustments with reason.
- FR-34 Create, edit and delete always ask for confirmation. An item that was ever used in a transaction cannot be deleted, only archived.

### 5.4 Attendance and leave
- FR-40 Daily attendance for students and employees. **No timing.** Students: Present or Absent (Leave when an application is approved).
- FR-41 Employee **attendance types are configurable** (create/edit/disable) with a pay factor. Defaults: Present, Absent, Paid Leave, Unpaid Leave. Half Day can be enabled.
- FR-42 Teachers mark their own class from a phone, with an offline queue (D-022).
- FR-43 Attendance Register (monthly), class-wise attendance report, attendance report by student or employee.
- FR-44 **Leave applications** for students and employees: apply, approve or reject; approved leave automatically marks attendance as Leave.
- FR-45 My Attendance for every employee. Teachers cannot mark any employee's attendance, including their own.
- Future: minimum attendance percentage for exams.

### 5.5 Salary
- FR-50 Salary structure per employee, effective-dated (basic, allowances, deductions). An increment is a new effective row. All employee types are supported.
- FR-51 **SSF/PF/tax are optional per employee**; none by default.
- FR-52 Advances with recovery; one-time earnings (such as festival bonus) and one-off deductions.
- FR-53 **Salary run per BS month:** the Accountant generates it from attendance and verifies it. On verification each employee's net salary is **credited to their ledger account, dated the last day of the month**. Owner approval is an optional setting. Payment is recorded when paid.
- FR-54 Payslip and employee (teacher) ledger. Teachers see only their own.

### 5.6 Academics and results
- FR-60 Four terminal exams per year plus class tests; marks are entered after each.
- FR-61 Each class's subjects have theory, practical and internal components, each with full and pass marks.
- FR-62 Grade and GPA scale configurable.
- FR-63 Subject teachers enter marks; the Principal (Manager) verifies; results are prepared together and then published.
- FR-64 Results **terminal-wise and yearly** (yearly formula configurable).
- FR-65 Pass leads to promotion; fail means the student stays in the same class. The pass rule is configurable (default: every component at or above its pass mark).
- FR-66 Report card and marksheet (terminal and yearly), A4.
- FR-67 Roll numbers per exam; class routine with clash warning.
- FR-68 **Certificates:** marksheet, character certificate, transfer certificate (TC). Sequential numbers, register, A4 print, history kept.
- FR-69 **Earlier terminals (mid-year start only):** marks of terminals already held can be imported (CSV, dry-run). If only subject totals exist, one total component per subject is used. Imported marks are flagged, locked, and count in terminal and yearly results.

### 5.7 Year-end (last days of Chaitra)
- FR-70 Steps: finalise yearly results, preview promotions (override with reason), run promotions (passed to next class, failed stay), carry each student's dues forward as the opening balance of the new year, close the fiscal year, open the new year on Baisakh 1, restart receipt numbers. A backup snapshot is taken before the run and the run needs explicit confirmation.
- FR-71 **Readiness checks:** the fiscal close is blocked until every Day Book is closed, salary runs are verified, yearly results are published and the trial balance is balanced.
- FR-72 **New-year setup copy:** after the new year opens, a wizard copies from the previous year: class fee structures, students' fee plans and still-valid concessions, class-subject-teacher mapping and marking components, class teachers, routine and weekly offs; last year's holidays come as drafts to review. It never overwrites existing data and is safe to run again.
- FR-73 **Corrections after close:** a closed fiscal year is locked. A mistake found in it is corrected by an adjustment entry dated in the open year, with a reason and a link to the original; the original and the closed reports do not change.
- FR-74 **The year follows the entry date.** There is no fiscal-year choice at login. Each entry's date decides its fiscal year, and the current year is the one containing today's BS date. A top-bar **View year** selector is for reading older years (closed years are read-only).
- FR-75 **Work never stops at the year change.** On Baisakh 1 the new year is already there: the next fiscal and academic year are created automatically **15 days before the year ends** (a setting) and just in time if somehow missing. The old year stays open until the Accountant closes it, so Chaitra entries and Baisakh entries run side by side. Until the new-year setup is done, fees, class mapping and routine continue from the previous year (clearly flagged). Only irreversible steps (promotions run, fiscal close) wait for their readiness checks.
- FR-76 **Back-dated entries.** An entry may carry an earlier date inside any open fiscal year; a reason is required when the date is before today (setting, default on). A purchase has a **bill date** and is paid by a separate payment dated when it is paid. If the entry belongs to a **closed** year it is posted in the open year as a prior-year item with a link to its real date and a reason.
- FR-77 **Year-end reminders.** From 15 days before the fiscal year ends, a banner with the days left shows on every page for Owner, Manager and Accountant, and a popup opens at login listing what must be completed before the year ends, only the items that concern that user's role and that are still open, each with a link: Day Books closed, Chaitra dues generated and collected, salary run verified and paid, purchases and bills entered, stock counted, employee and student attendance complete, leave applications decided, marks verified, yearly results published, promotion preview reviewed, trial balance balanced. In the last 3 days the popup shows at every login and the banner turns to the alert colour. Reminders never block daily work. After the year ends the banner stays until the old year is closed.

### 5.8 Communication and portal
- FR-80 Events calendar in BS; holidays feed attendance. Messages and announcements. SMS through a pluggable adapter (D-016). Student/guardian OTP portal (read-only).

### 5.9 Boarding (future)
- FR-90 Hostel rooms and beds, night attendance, mess, laundry, outpass, guardian visits, health room.

### 5.9 Configuration, reports and lists (D-045 to D-047)
- FR-80 **Configure button** on every entry and master form: switch optional fields on or off for the school; core fields are locked on; hidden fields keep their data; changes are audited; permitted roles per D-045.
- FR-81 **Report toolbar:** every report opens on Today with presets Today, Yesterday, This month, Previous month, Quarter 1-4, This year and Custom (BS fiscal months). Not-date-based reports open "as of today".
- FR-82 **Pagination:** every list, report and data table is server-paged (50 default, 25/50/100), totals come from the whole filter, big selects are search boxes, exports and prints stream. Nothing loads an unbounded list.
- FR-83 **Settings:** option to block back-dated cash and bank entries (D-056); editable fiscal and academic year labels.
- FR-84 **Student attendance** list with number, roll, name and a Status popup (Present/Absent/Leave) with remarks for exceptions (D-054).
- FR-85 **Academic masters:** subject defaults, credit hours, class group, periods per week, optional subject; grade descriptions; exam weightage, remarks and division; certificate fields (D-049, D-055).
- FR-86 **Transport:** routes with vehicle, driver and stops with fees; chosen at admission (D-050).
- FR-87 **Purchases and payments:** supplier bill number, discount, optional VAT and TDS, attachments, payment against a purchase or on account (D-051, D-053).
- FR-88 Employee advance reason and bank; salary run overtime (entered by hand) and remarks; employee attendance remark; leave half-day and attachment; holiday type and audience; message attachment and schedule.
- FR-89 Fee head category, refundable flag (D-057 open), default frequency; fee structure due day and new/old students; plan valid from/to; concession approver and sponsor; supplier PAN/VAT, contact, email; item code, unit, description; founder address, email, capital share; user phone and last login (view only); school profile extras (phone, email, website, principal, school code, stamp and signature images).

## 6. Business rules

### 6.1 Salary calculation
```
basis_days   = setting: calendar days of the BS month | fixed 30 | working days
payable_days = Σ over days of the attendance type's pay_factor
               (default: Present 1, Absent 0, Paid Leave 1, Unpaid Leave 0, Half Day 0.5)
               + holidays + weekly offs counted as paid
earned_gross = monthly_gross × payable_days / basis_days   (not above monthly_gross)
net_pay      = earned_gross + one-time earnings
               − optional statutory deductions − advance recovery − other deductions
```
- Integer paisa; round half up once per line.
- A run cannot be verified while any day is unmarked, unless the Accountant chooses "treat unmarked as present" (audited).
- A verified run is immutable; fix it with a reversal or an adjustment line next month.
- Ledger on verification, dated the last day of the month: Dr Salary Expense; Cr Salary Payable (net); Cr Employee Advances (recovery); Cr Statutory Payable. On payment: Dr Salary Payable; Cr Cash or Bank.

### 6.2 Fees, receipts and corrections
- Dues are posted at month end: Dr Student Receivable, Cr Fee Income by head. Payment: Dr Cash or Bank, Cr Student Receivable, oldest due first unless chosen.
- Two receipt series, each sequential per fiscal year with no gaps: **Student Receipt** and **Journal Receipt**. Prefixes are settings. A reversed receipt keeps its number and prints REVERSED.
- Correction = reverse (exact opposite entry; the original shows REVERSED) or adjust (a separate adjusting entry linked to the original, for example reducing a student's due). Always with a reason, always audited. A closed fiscal year is locked: reversing an entry in it is refused; use an adjustment dated in the open year (FR-73). Balance-sheet balances (cash, banks, dues, payables, stock) continue across years; only income and expense restart.
- Sales on account are added to the student's dues. Sales and purchases appear in the Day Book.

### 6.3 Calendar and numbers
- BS dates with English month names (Baisakh, Jestha, ...). Currency "Rs." with lakh-crore grouping (Rs. 1,25,000.00).

### 6.4 Defaults ("standard rules"; all editable settings, D-021)

| Area | Default |
|---|---|
| Fiscal year and academic year | Baisakh 1 to end of Chaitra |
| Fee cycle | Monthly; dues generated at month end |
| Late fine, concessions | Off until used |
| Receipt numbers | `{prefix}-{fiscal year}-{6-digit}` unless the school designs its own (FR-22); separate series for student and journal receipts; reset each fiscal year |
| Report opening range | Today |
| Block back-dated cash/bank entries | Off |
| Optional form fields | Core fields on; optional fields on until switched off |
| Weekly off | Saturday |
| Salary basis days | Calendar days of the BS month |
| Statutory deductions | None until configured per employee |
| Teacher attendance edit window | Same day; Owner/Manager any day |
| Grading | Standard percentage → grade → GPA template, editable |
| Pass rule | Every component at or above pass mark |
| Yearly result | Equal-weight combination of the four terminals, editable |
| Owner approval for reversals and salary | Off |
| Receipt print | A4, one or two copies per page |

## 7. Non-functional requirements

- **Scale:** 2,000 students, 50 teachers, about 100 concurrent users at peak.
- **Devices:** all teachers have smartphones; the school's PCs may be old (Windows 7, Chrome 109). Responsive for large, medium and phone screens; installable PWA.
- **Printing:** A4 laser printer only. Receipts, Day Book, registers, report cards, certificates are A4 layouts.
- **Language:** English only everywhere (UI, reports, receipts, report cards, certificates).
- **Network:** unstable internet; offline tiers per D-022 and D-024.
- **Performance:** lists under 2 seconds on a typical school PC; every list server-paged, 50 rows per page by default (FR-82).
- **Availability and recovery:** daily backups; lose at most 24 hours; restore within 4 hours.
- **Integrity:** the ledger always balances; reports reconcile to the Day Book.
- **Audit:** every create, update, reverse and adjust is logged.
- **Start:** fresh start with opening balances; import tools available (D-023).

## 8. Reports

Client list: **student ledger, employee (teacher) ledger, Day Book, outstanding report, monthly report, class-wise attendance report, attendance report, receipt register, payment register, sales register, purchase register.** Additional: trial balance, income and expense, stock ledger, salary sheet, fee collection summary, exam results.

All reports: opens on Today with date presets (FR-81), custom BS range, server paging, CSV/Excel export, A4 print.

**Day Book report layout (A4):**
1. Header: school, date, prepared by.
2. Student receipts: number of students who paid; list (receipt no., student, class, mode, amount); total.
3. Journal receipts (non-students): list; total.
4. Expenses and payments: list; total.
5. Sales and purchases: list; totals.
6. Bottom: opening and closing **cash**, and the closing balance of **each bank account**.

## 9. UI requirements (see DESIGN.md)

Small fonts, no unnecessary bold, headings and paragraphs only where they matter, large/medium/phone layouts, a pleasant and quick feel, at most three colours and one font family controlled from one CSS file, confirmation popups for every create/edit/delete that matters.

## 10. Phases and milestones

| Milestone | Contents | Outcome |
|---|---|---|
| M1 | Phases 0-1: foundation, students, employees, fees, receipts, vouchers, suppliers, inventory and sales, Day Book and day closing | The accounts office runs on the system |
| M2 | Phase 2: attendance, leave, salary | Attendance and salary automated |
| M3 | Phase 3: exams, results, report cards, certificates, year-end | Academic work and year-end |
| M4 | Phase 4: founders, transport, reminders, full reports | Complete reporting |
| M5 | Phase 5: events, messages, SMS, OTP portal | Communication |
| M6 | Phase 6: boarding | Hostel and related |
| Go-live | Phase 7 | Opening balances, parallel run, training |

Details in `docs/TASKS.md`.

## 11. Risks

| Risk | Mitigation |
|---|---|
| Large scope | Phases; one task per session; owner tests each step |
| Wrong money logic | One ledger, integer paisa, tests for every posting flow |
| Unstable internet | Offline tiers, safe retries, idempotency |
| Old PCs | Tailwind 3.4, Chrome 109 checks, light pages |
| Year-end mistakes | Preview, confirmation, backup snapshot, rehearsal on fake data |
| Rules not fully known (grading, yearly formula) | Configurable settings; confirm before the dependent task |

## 12. Glossary

BS/AD: Nepali/Gregorian calendar · Paisa: 1/100 rupee · Day Book: chronological list of money entries · Ledger: account-wise debits and credits · IEMIS: education management information system code · TC: transfer certificate · Terminal: a main exam of the year.

## 13. Client answers (confirmed) and remaining open items

Confirmed: four terminals plus tests; theory/practical/internal marks; fail repeats class, pass is promoted; terminal and yearly results prepared by subject teachers and principal; certificates (character, TC, marksheet); year-end at the end of Chaitra with dues carried forward; fees vary per student and dues are added at month end; optional concessions and late fine; transport now, hostel and mess later; accountant does corrections; student receipt and journal receipt; day-end matching of cash and multiple banks; optional SSF/PF/tax; accountant generates and verifies salary, credited at month end; daily present/absent with leave applications; one computer and one A4 laser printer; all teachers have smartphones; English only; fresh start with opening balances plus import; sale of books, uniform items.

Open items (resolve before the dependent task):
1. Grading scale values, GPA table and pass rule detail (before T3.1).
2. Yearly result formula (before T3.5).
3. Sample marksheet, character certificate and TC formats (before T3.6, T3.7).
4. Receipt prefixes, numbering style (confirm D-048 reading), and the last used number of each series if starting mid-year (before T1.11b and T1.14).
9. Refundable fee heads (D-057), optional-subject assignment and credit-hour GPA (D-049), who may use Configure (D-045), fee bill meaning (D-052).
5. SMS provider (not needed to start).
6. Hosting fee agreement (before go-live).
7. Go-live date and cut-off date for opening balances (before T7.3).
8. Internet type and outage pattern (before T7.2).
