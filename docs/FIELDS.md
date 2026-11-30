# FIELDS

Version 0.1. Field inventory for every screen, from the owner's reviewed sheet. **Core** = always on. **Existing** = already planned. **New** = added by the owner (all Must now); each new field is optional and switchable with the Configure button (D-045) unless marked core. Build each form from this list; post the Field Sheet and wait for "ok" (AGENT.md).

Open questions are in DECISIONS.md (D-045, D-049, D-052, D-057).


## Masters

### 1. School profile
- Existing: School name, Logo, Address, Registration / PAN number
- New (optional, Configure): Phone; Email; Website; Principal's name and designation (for certificates); School code; Stamp and signature images for receipts and certificates

### 2. Fiscal year
- Existing: Year label (BS, e.g. 2083/84), Start date (Baisakh 1), End date (end of Chaitra), Status (draft / open / closed)
- Owner note: year label must be editable

### 3. Academic year
- Existing: Year label (BS), Start date, End date, Is current year
- Owner note: year label must be editable

### 4. Settings
- Existing: Setting name, Value, Effective from.
Settings named in docs: fiscal year start, receipt prefix and format, fee cycle, late fine, discount rules, salary basis days, weekly off, attendance edit window, back-dating reason and limit, year-end reminder days, next-year create days, login lock rules, receipt copies per A4 page
- New (optional, Configure): prevent back date entry of cash and bank account
- Owner note: back date entry band karne ka option
- Note: Back-date block for cash and bank (D-056).

### 5. Users and roles
- Existing: Username, Email (required for Owner), Full name, Status, Roles (Owner / Manager / Accountant / Teacher; more than one allowed), Must change password, Linked employee
- New (optional, Configure): Phone number; Last login (view only)

### 6. Number series
- Existing: Series (student number, student receipt, journal receipt, voucher, purchase, sale, character certificate, TC, marksheet), Fiscal year, Next number, Prefix, Number of digits, Restart every year (yes / no)
- New (optional, Configure): valid date(start/end date); numbering style(auto number; alfanumeric; numeric); option(prefix; suffix; body lenth; total lenth; start number; end number)
- Owner note: numbering series custom customization type ka hona chahiye jisse khudse pura numbing system de sake
- Note: Custom design per D-048.

### 7. Class
- Existing: Class name, Display order (working fields; docs do not list more)
- New (optional, Configure): Class group (primary / secondary); subject

### 8. Section
- Existing: Class, Section name (working fields)

### 9. Subject
- Existing: Subject name, Subject code (working fields)
- New (optional, Configure): Subject type (compulsory / optional); Language; exam tyep(Theory + Practical, Theory Only, Practical Only); marks(theory, practicle); credit hour(theory, practicle)
- Note: Defaults for marks and credit hours; class subject can override (D-049).

### 10. Class subject
- Existing: Class, Subject, Subject teacher
- New (optional, Configure): Periods per week; Optional subject flag

### 11. Subject marks components
- Existing: Class subject, Component (Theory / Practical / Internal), Full marks, Pass marks

### 12. Class teacher
- Existing: Class, Section, Teacher (employee), Academic year

### 13. Grade scale
- Existing: Scale name, Percentage range to Grade, GPA for each grade, Pass rule, Yearly result formula (setting)
- New (optional, Configure): Grade description (e.g. Outstanding)

### 14. Class routine
- Existing: Class, Section, Weekday, Period number, Subject, Teacher, Start time, End time

### 15. Student
- Existing: Student: Date of joining, Student number (permanent), IEMIS code, Roll number, Class, Section, Status (active / inactive), Status reason, Status date
Personal: Birth certificate no., Name, Gender, Date of birth, Blood group, Province, District, Municipality, Ward no., Tole
Accounts: Old ledger name, Opening date, Opening balance
Linked: Family (siblings), Transport route
- New (optional, Configure): Photo; Previous school and class; Nationality; Day scholar / hostel; Emergency contact; Medical notes; Transport pickup point, fee and start month (route exists in the database but is not on the admission form); Fee plan lines and concessions on the form; Documents received checklist
- Note: Transport stop fee comes from the route stop (D-050). Day scholar/hostel: hostel shows Updated soon. Medical notes and emergency contact are restricted (SECURITY §5).

### 16. Guardian
- Existing: Student, Relation (father / mother / grandfather / other), Name, Phone, Email, Province, District, Municipality, Ward no., Tole, Is primary contact
- New (optional, Configure): Occupation; Alternate phone; Emergency contact flag

### 17. Family (siblings)
- Existing: Family label; Students linked (suggested from matching parent name and phone, confirmed by hand)

### 18. Employee
- Existing: Employee code, Name, Employment type (permanent / contract / part-time / daily wage), Designation, Phone, Joining date, Status, Status reason, Status date, Linked login user
- New (optional, Configure): Photo; Date of birth; Gender; Address; Email; Qualification; PAN / citizenship no.; Bank account for salary; SSF / PF number (optional); Emergency contact; Subjects taught; Documents
- Note: Subjects taught is read from the class-subject-teacher mapping (not typed).

### 19. Founder
- Existing: Name, Phone, Status
- New (optional, Configure): Address; Email; Share or capital percentage

### 20. Chart of accounts
- Existing: Account code, Name, Type (asset / liability / equity / income / expense), Parent account, System account flag

### 21. Income and expense heads
- Existing: Head name, Kind (income / expense), Linked account
- New (optional, Configure): Head group; Default payment method

### 22. Bank account
- Existing: Account name, Bank name, Masked account reference, Linked ledger account, Active

### 23. Fee head
- Existing: Name, Income account, Active
- New (optional, Configure): Category (tuition / admission / exam / transport ...); Refundable or not; Default frequency
- Note: Refundable flag stored; accounting open (D-057).

### 24. Fee structure
- Existing: Academic year, Class, Fee head, BS month (blank = all months), Amount
- New (optional, Configure): Due day of month; New / old students

### 25. Student fee plan
- Existing: Student, Fee head, BS month, Amount, Reason
- New (optional, Configure): Valid from / to

### 26. Concession
- Existing: Student, Type (discount / scholarship / sibling / staff-child), Fee head (optional), Fixed or percent, Value, Valid from, Valid to, Reason, Active
- New (optional, Configure): Approved by; Scholarship / sponsor name

### 27. Salary structure
- Existing: Employee, Effective from, Basic salary
Components: Name, Earning or deduction, Amount or percent, Statutory flag (SSF / PF / tax)

### 28. Attendance type
- Existing: Code, Name, Applies to (student / employee / both), Paid fraction, Is leave, Active.
Seeded: Present, Absent, Paid Leave, Unpaid Leave, Holiday; Half Day (off by default)
- New (optional, Configure): Short code shown on registers

### 29. Supplier
- Existing: Name, Phone, Address (working fields)
- New (optional, Configure): PAN / VAT no.; Contact person; Email;

### 30. Inventory item
- Existing: Item name, Category, Has size variants
- New (optional, Configure): Item code; Unit; Description

### 31. Item variant (size)
- Existing: Item, Label (e.g. size), Purchase price, Sale price, Reorder level

### 32. Transport route
- Existing: Route name, Fee (working fields)
- New (optional, Configure): Vehicle number; Driver name and phone; Stops / pickup points; Fee by distance
- Note: Stops carry the fee; replaces local address (D-050).

### 33. Local address (area)
- Existing: Area name
- New (optional, Configure): Ward / municipality; Linked route
- Note: Becomes the stop list of a route (D-050).

### 34. Holiday / event
- Core (T5.1): Title, Type (holiday = school closed / exam / event / meeting / other), Start date, End date, All day, Audience (All / Staff / Students)
- Optional (Configure): Start time and End time (HH:MM, only when not all day), Note (up to 500)
- Note: a holiday is always all day; "Is holiday" is derived from the type. Holiday drafts copied by the new-year setup count only after Confirm (D-128).

### 35. Address lookups
- Existing: Province, District, Municipality (from an official list)


## Entries

### 1. Dues generation (month end)
- Existing: BS month, Classes (or all); result per student and fee head: Amount, Concession, Late fine (optional), Status
- New (optional, Configure): Due date; Exclude students; Remarks
- Owner note: dues generate hone ke baad one single button for bill jisse sabhi students ka bill ek hi baar me generate ho jaye
- Note: Followed by Generate bills and Print all (D-052).

### 2. Student receipt
- Existing: Receipt no., Student (search by number or name), Paid by (name), Date, Payment method (cash / bank / cheque / e-wallet), Bank account, Reference no., Dues paid (allocation), Discount and reason, Total, Status, Print copies (1 or 2 per A4)
- New (optional, Configure): Remarks; Cheque date and bank; Advance amount; Received by (auto)

### 3. Journal receipt
- Existing: Receipt no., Date, Received from (name), Phone, Income head, Amount, Payment method, Bank account, Narration, Status
- New (optional, Configure): Address; Reference no.

### 4. Payment / expense voucher
- Existing: Voucher no., Date, Type (expense / payment), Paid to, Head, Amount, Payment method, Bank account, Narration, Status
- New (optional, Configure): Bill number; Attachment; Approved by; TDS / tax

### 5. Purchase
- Existing: Purchase no., Supplier, Bill date, Lines (Item and size, Quantity, Rate), Total, Status
- New (optional, Configure): Supplier bill number; Discount; VAT; Attachment

### 6. Supplier payment
- Existing: Supplier, Date, Amount, Payment method, Bank account, Reference
- New (optional, Configure): Against which purchase; Narration
- Owner note: issme against which purchase or debit on account hona chahiye
- Note: Allocate against a purchase or keep as advance on account (D-053).

### 7. Sale
- Existing: Sale no., Date, Buyer (student / other), Buyer name, Lines (Item and size, Quantity, Rate), Payment (cash / bank / on account), Bank account, Total
- New (optional, Configure): Discount; Remarks

### 8. Stock adjustment and opening stock
- Existing: Item and size, Quantity (in / out), Date, Reason

### 9. Employee advance
- Existing: Employee, Amount, Given on, Monthly recovery, Balance, Payment method
- New (optional, Configure): Reason; Bank account

### 10. Salary adjustment (bonus / deduction)
- Existing: Employee, Month (BS), Kind (earning / deduction), Amount, Reason

### 11. Salary run
- Existing: Month (BS), Employee, Payable days, Basis days, Gross, Earned amount, One-time earnings, Statutory deductions, Advance recovery, Net pay, Status (draft / verified / paid), Payment (method, bank, date)
- New (optional, Configure): Overtime; Remarks per employee

### 12. Founder entry
- Existing: Founder, Date, Type (capital in / withdrawal), Amount, Payment method, Bank account, Narration

### 13. Reverse / Adjust
- Existing: Original entry, Reason; Adjust only: Student or ledger, Amount, Direction, Date

### 14. Opening balance
- Existing: Party type (student / employee / supplier / cash / bank / stock / founder), Party, Old ledger name, As-of date, Amount
- New (optional, Configure): old ledger number(optional)

### 15. Day closing
- Existing: Date, Cash in system, Cash counted, Difference, Each bank: system balance and counted balance, Note, Closed by

### 16. Student attendance
- Existing: Date, Class, Section, Student, Attendance type (Present / Absent / Leave), Marked by
- New (optional, Configure): Remark per student
- Owner note: attendance list me student no. roll no. name aur status column hona chahiye status column me click karne pe popup khule jisme present/absent/leave ka option aaye aur present pe select karke ok karne pe status column me present dikhaye aur absent or leave me select karne pe remarks ka box aaye aur usme remarks likhke save kar sake
- Note: Status popup per D-054; Mark all present stays.

### 17. Employee attendance
- Existing: Date, Employee, Attendance type, Marked by
- New (optional, Configure): Remark

### 18. Leave application
- Existing: Applicant type (student / employee), Applicant, Leave type, From date, To date, Reason, Status (pending / approved / rejected), Applied by, Decided by, Decided at
- New (optional, Configure): Attachment; Half-day option

### 19. Student admission
- Existing: Uses all fields of the Student, Guardian and Accounts sections in the Masters sheet
- New (optional, Configure): Transport route, pickup point and fee start month; Fee plan lines; Concessions; Admission fee receipt at admission; Documents received

### 20. Deactivate student / TC
- Existing: Student, New status (inactive), Reason (left / TC issued / passed out), Date, TC number
- New (optional, Configure): Reason for leaving (text); Dues cleared check

### 21. Re-admission
- Existing: Student (same student number), Date, Class, Section, Roll number, Reason

### 22. Sibling link
- Existing: Student, Family, Confirmation

### 23. Exam creation
- Existing: Kind (terminal / class test), Terminal number (1 to 4), Exam name, Academic year, Class, Dates, Subjects with components (full and pass marks), Status
- New (optional, Configure): Weightage of this exam in the yearly result

### 24. Roll numbers by exam
- Existing: Exam, Student, Roll number

### 25. Marks entry
- Existing: Exam, Subject component, Student, Marks, Absent, Entered by, Submitted, Locked, Source (entered / imported)
- New (optional, Configure): Remark

### 26. Results verify and publish
- Existing: Exam, Student, Total, Full total, Percentage, GPA, Grade, Rank, Result (pass / fail), Status (draft / verified / published), Verified by, Published at.
Yearly: Class, Student, Aggregate, Rank, Result
- New (optional, Configure): Teacher remarks; Division

### 27. Certificate issue
- Existing: Type (character / transfer / marksheet), Student, Certificate number, Issued on, Issued by, Data snapshot, Status (issued / void), Void reason
- New (optional, Configure): Conduct remark; Date of leaving; Last class attended; Reason for leaving; Purpose
- Owner note: with configuration settings
- Note: Template fields switchable through Configure (D-055).

### 28. Promotion run
- Existing: Academic year, Student, Current class, Result (pass / fail), New class, section and roll number, Override reason

### 29. Fiscal close
- Existing: Fiscal year, Readiness checks, Closing entry, Status

### 30. New-year setup copy
- Existing: From year, To year, Sections to copy (fee structure, fee plans, concessions, class-subject-teacher, class teachers, routine, weekly offs, holidays), Counts, Run by

### 31. Message / announcement
- Existing: Title, Text, Recipients (roles / classes), Date, Channel (in-app / SMS), Sent by
- New (optional, Configure): Attachment; Schedule


## Reports and prints

Reports are listed in PRD §8. Every report opens on Today, has date presets, is paged and exports CSV/Excel (D-046, D-047). Print layouts are A4.
