# ARCHITECTURE

Version 0.1 · 2026-11-22

## 1. Overview

A single web application (PWA) with a PostgreSQL database. Browser clients call Next.js route handlers (`/api/v1`), which validate input, then call Supabase (Postgres) using the signed-in user's session so Row Level Security applies. Money-affecting operations run inside Postgres functions so they are atomic.

```
Browser / PWA (desktop, Android, iOS)
   │  HTTPS, session cookie
   ▼
Next.js (App Router)
   ├─ UI pages (React, TanStack Query cache)
   └─ /api/v1 route handlers (Zod validation, role check)
          │  user-scoped Supabase client (RLS on)
          ▼
Supabase: PostgreSQL + Auth
   ├─ tables with RLS
   ├─ functions (RPC): post_journal, collect_payment, generate_dues, approve_salary_run ...
   └─ audit_logs (append-only)
```

The service-role key is used only in server-side admin tasks (creating users, seed, backups) and never reaches the browser.

## 2. Tech stack

| Area | Choice | Notes |
|---|---|---|
| Framework | Next.js 15 (App Router), React, TypeScript strict | |
| Styling | Tailwind CSS **3.4** (pinned) + one theme file | v4 needs newer browsers than Windows 7's Chrome 109; see section 15 |
| Data fetching | TanStack Query | client cache, see section 6 |
| Validation | Zod | shared schemas for API and forms |
| Database/Auth | Supabase (PostgreSQL, Auth, RLS) | free tier for dev/pilot; paid plan for production |
| PWA | Service worker for static assets only | never cache financial API responses |
| Tests | Vitest, Playwright (critical flows) | RLS tests with different user sessions |
| Dates | own BS month table `lib/dates-bs-data.ts` + `lib/dates-bs` (D-060) | supported 2000-2083 BS; add each year from the official calendar |
| Exports | CSV, XLSX, print CSS / PDF | |

## 3. Folder structure

```
/src
  /app
    /(auth)/login
    /(app)/...                 # pages grouped by menu section
    /api/v1/...                # route handlers
  /modules/<module>/           # students, employees, fees, ledger, attendance, salary, exams, ...
    /components  /server  /schemas  /queries  /tests
  /lib
    money.ts  dates-bs.ts  format.ts  roles.ts  errors.ts
    /supabase (server.ts, client.ts, admin.ts)
  /components/ui               # design system primitives
  /config/modules.ts           # module registry (D-011)
  /styles/theme.css            # the ONLY place for colours, fonts, sizes (D-031)
/supabase
  /migrations   seed.sql   /tests (RLS + function tests)
/docs
```

## 4. Data model

Conventions for every table: `id uuid pk`, `school_id uuid not null`, `created_at`, `created_by`, `updated_at`; `deleted_at` where soft delete applies. Money columns are `bigint` ending in `_paisa`. Enumerations are Postgres enums or check constraints. All foreign keys are indexed. Names below are working names; the agent may refine them but must record changes here.

### 4.1 Platform
- `schools`, `profiles` (user_id, school_id, full_name, username unique per school, email nullable (required for Owner), employee_id nullable, status, must_change_password, password_changed_at), `user_roles` (user_id, role: owner|manager|accountant|teacher; many per user)
- `school_settings` (key, value jsonb, effective_from; see section 13)
- `audit_logs` (insert-only: user, action, table, record id, before/after, at, ip) — a trigger rejects UPDATE and TRUNCATE for every role, and DELETE except the daily `audit_retention_purge()` of sign-in rows (2 years) and health reads (3 years) (D-154); only the Owner reads it; written through `log_audit()` (session user and school, never caller-supplied; the IP only from `p_ip`, which the app takes from `clientIp()`, D-152)
- T1.1 helpers: `auth_school_id()` (null for an inactive user), `has_role(role)`. App users get SELECT only on the platform tables; writes come through SECURITY DEFINER functions in T1.3/T1.4 (D-071). `profiles` and `user_roles`: own row, or the whole school for the Owner. Enums `app_role`, `user_status` (active|inactive), `year_status` (draft|open|closed).
- `number_series` (id, school_id, document_type, type auto|numeric|alphanumeric, prefix, suffix, body_length, total_length, start_no, end_no, valid_from, valid_to, last_no, restart_each_year) — gap-free via row lock inside the valid range; raise only, never at or below a used number; Owner or Accountant; audited (D-035, D-048)
- `form_field_settings` (school_id, screen, field_key, enabled, required) — D-045, §20
- `attachments` (school_id, owner_table, owner_id, path, size, mime) — private bucket, signed URLs (D-051)

### 4.2 Years and academic structure
- `fiscal_years` (label_bs e.g. 2083/84, start_date, end_date, status: open|closed)
- `academic_years` (label_bs e.g. 2083, start_date, end_date, status: draft|open|closed) — same dates as the fiscal year by default; the current year is the one containing today (§18, D-071)
- `classes`, `sections`, `subjects`
- `class_subjects` (class_id, subject_id, teacher_id)
- `class_subject_components` — see §4.8 (T3.1)
- `class_teachers` (class_id, section_id, teacher_employee_id, academic_year_id) — drives the "own class" rule
- `class_routines` (academic_year_id, class, section, weekday, period_no, start/end time, class_subject_id, teacher_employee_id, room) — T3.8, D-116; clashes warned (teacher, room, class section)

### 4.3 People
- `students`: `student_no` (unique per school, permanent, never reused), `iemis_code`, `birth_certificate_no`, name, gender, dob, blood_group, joined_on, class_id, section_id, roll_no, province, district, municipality, ward_no, tole, `family_id`, transport_route_id, `old_ledger_name`, `opening_date`, `opening_balance_paisa`, status (active|inactive), status_reason, status_date
- `student_status_history` (student_id, status, reason, date, by) — TC, re-admission, etc.
- `student_guardians` (student_id, relation: father|mother|grandfather|other, name, phone, email, province, district, municipality, ward_no, tole, is_primary)
- `families` (id, label) — siblings share one family_id (suggested from matching parent name and phone, confirmed manually)
- `employees` (code, name, employment_type: permanent|contract|part_time|daily_wage, designation, phone, joined_on, status, status_reason, status_date, user_id nullable)
- `founders` (name, phone, status)
- Address lookups `provinces`, `districts`, `municipalities` are seeded from an official list (the seed file names its source); student and guardian address columns point to them, with `ward_no` and `tole` as text.
- Restricted columns: `birth_certificate_no`, `iemis_code`, `blood_group` (SECURITY §5).
- T1.8 as built (D-082): `students` also has `status_reason` (enum left|tc_issued|passed_out), `status_note`, `tc_no`, `residence_type`, the optional FIELDS §15 columns and `documents_received` (comma list). `student_status_history` has `event` (admitted|deactivated|readmitted). `families.label`. Restricted columns add `medical_notes` and `emergency_contact_*`. `transport_route_id` waits for T4.2.

### 4.4 Ledger (core of all money)
- `accounts` (code, name, type: asset|liability|equity|income|expense, parent_id, is_system)
- `journal_entries` (entry_no, entry_date, narration, source_type, source_id, status: posted|reversed, reversed_by, fiscal_year_id, prior_year_ref nullable)
- `journal_lines` (entry_id, account_id, debit_paisa, credit_paisa, party_type: student|employee|supplier|founder|null, party_id)
- `bank_accounts` (name, bank_name, account_ref_masked, ledger_account_id, is_active) — each bank has its own ledger account
- `day_closes` (close_date, cash_system_paisa, cash_counted_paisa, difference_paisa, bank_snapshot jsonb, note, closed_by): locks cash and bank movements dated that day; entries that do not touch cash or bank may still be dated into it while the fiscal year is open (D-040)
- `income_expense_heads` (name, kind: income|expense, account_id)
- Constraints: one of debit/credit per line; per entry debits = credits (function check + deferred constraint trigger); no UPDATE/DELETE on posted rows.

System accounts seeded: Cash in Hand, Bank (one per bank account), Student Receivable, Employee Advances, Inventory, Salary Expense, Salary Payable, Statutory Payable, Supplier Payable, Fee Income (per fee head), Sales Income, Founder Capital, Founder Drawings, Concessions Allowed, Fee Adjustments, Other Income, Other Expense, Opening Balance Equity, Accumulated Surplus.

### 4.5 Fees and receipts
- `fee_heads` (name, income_account_id, is_active)
- `fee_structure_lines` (academic_year_id, class_id, fee_head_id, bs_month nullable = all months, amount_paisa) — class and month wise
- `student_fee_overrides` (student_id, fee_head_id, bs_month nullable, amount_paisa, reason) — fees are not fixed per student
- `concessions` (student_id, type: discount|scholarship|sibling|staff_child, fee_head_id nullable, kind: fixed|percent, value, valid_from, valid_to, reason, is_active)
- `dues` (student_id, fee_head_id, period_label_bs, period_start, amount_paisa, concession_paisa, adjustment_paisa, paid_paisa, status: open|partial|paid|void, journal_entry_id, brought_forward_from nullable) — unique (student_id, fee_head_id, period_start)
- `payments` = student receipts (receipt_no, student_id, paid_by_name, paid_on, method: cash|bank|cheque|ewallet, bank_account_id, reference, total_paisa, status: posted|void, journal_entry_id, idempotency_key)
- `payment_allocations` (payment_id, due_id, amount_paisa)
- `journal_receipts` (receipt_no, received_from, phone, income_head_id, amount_paisa, method, bank_account_id, narration, status, journal_entry_id, idempotency_key)
- `receipt_print_log` (receipt_kind student / journal, receipt_id, printed_by, printed_at) — insert-only; one row per opening of a receipt print page; the second and later prints say DUPLICATE (D-147)
- `vouchers` (voucher_no, kind: expense|payment, paid_to, head_id, amount_paisa, method, bank_account_id, narration, status, journal_entry_id, idempotency_key)
- `adjustments` (kind: student_dues|ledger, student_id nullable, amount_paisa, direction, reason, journal_entry_id)

### 4.6 Attendance and leave
- `attendance_types` (code, name, applies_to: student|employee|both, paid_fraction numeric(3,2), is_leave, is_active, is_system) — seeded defaults: Present, Absent, Paid Leave, Unpaid Leave, Holiday; Half Day inactive
- `student_attendance` (student_id, class_id, section_id, date, type_id, marked_by, marked_at, source: manual|leave|holiday) — unique (student_id, date)
- `employee_attendance` (employee_id, date, type_id, marked_by, marked_at, source) — unique (employee_id, date)
- `leave_applications` (applicant_kind: student|employee, student_id, employee_id, type_id, from_date, to_date, reason, status: pending|approved|rejected, applied_by, decided_by, decided_at) — approval writes attendance rows with source `leave`
- `calendar_events` (title, event_type: holiday|exam|event|meeting|other, start_date, end_date, is_holiday = type holiday, all_day, start_time, end_time, note, applies_to: both|staff|students, is_draft, copied_from, archived_at, deleted_at) — only a confirmed, active holiday (`holiday_title()`) is a day off: a trigger refuses any mark other than Holiday on it (staff: Holiday or Present for staff who worked), and it is not a working day for the result card (`student_result_days()`) or salary (`day_off_reason()`) (T5.1, D-128)

### 4.7 Salary
- `salary_structures` (employee_id, effective_from, basic_paisa)
- `salary_components` (structure_id, name, kind: earning|deduction, amount_paisa or percent, is_statutory) — statutory rows exist only for employees who need them
- `employee_advances` (employee_id, amount_paisa, given_on, monthly_recovery_paisa, balance_paisa, journal_entry_id)
- `salary_adjustments` (employee_id, year_bs, month_bs, kind: earning|deduction, amount_paisa, reason) — bonus and one-off items
- `salary_runs` (month_bs, year_bs, period_start, period_end, status: draft|verified|paid|reversed, auto_generated, verified_by, verified_at, owner_approved_by nullable, journal_entry_id)
- `salary_slips` (run_id, employee_id, payable_days, basis_days, gross_paisa, earned_paisa, deductions jsonb, advance_recovery_paisa, net_paisa, paid_paisa, status)

### 4.8 Academics and certificates
- `grading_settings` (school_id pk, result_display, overall_grade_from, combine_theory_practical, rank_scope, rank_order, yearly_mode, attendance_box, extra_components text[]) and `grading_bands` (min_percent, max_percent numeric(5,2), grade, grade_point, division, remark) — T3.1, D-109; replace the planned `grade_scales`. Read through `grading_config()`; written by `grading_save()` / `grading_reset_bands()` (O/M, audited)
- `class_subject_components` (class_subject_id, component: theory|practical|internal|discipline|homework|attendance|handwriting|presentation, full_marks, pass_marks numeric(6,2)) — T3.1; `class_subjects.credit_hours` / `subjects.credit_hours` hold the one credit-hour value (D-101)
- `exams` (kind: terminal|final|class_test, terminal_no 1-4 for terminals, name, academic_year_id, class_id, start_date, end_date, weightage numeric(5,2), status: draft|open|closed) — T3.2, D-110
- `exam_subjects` (exam_id, class_subject_id, credit_hours, paper_date) and `exam_subject_components` (exam_subject_id, component, full_marks, pass_marks) — the Marks Setup, copied from the class subject on create, editable per exam (T3.2)
- `classes.class_code` (2 digits) and `grading_settings.symbol_pattern` (token list, D-107/D-110)
- `student_rolls` (academic_year_id, class_id, section_id, student_id, roll_no; unique per class + section + year) and `exam_symbols` (exam_id, student_id, section_id, roll_no, symbol_no unique per exam, is_manual) — T3.3, D-111; exam status draft → open locks symbol numbers
- `marks` (exam_id, exam_subject_id, component, student_id, marks numeric(6,2), absent, source: entered|imported, entered_by, entered_at), `marks_sheets` (exam_subject_id, section_id, status: open|submitted|verified) and `marks_sync_batches` (batch ids) — T3.4, D-112
- `result_publications` (kind exam|year, exam_id, academic_year_id, class_id, mode, status published|unpublished, summary jsonb with settings, bands, exams and the highest per subject, published / unpublished by, at, reason) and `student_results` (publication_id, student_id, section_id, roll_no, result, percentage, rank, data jsonb = the full result of `results_compute()`) — T3.5, D-113; replace the planned `result_summaries` and `yearly_results`
- `result_attendance_entries` (academic_year_id, class_id, exam_id null = yearly, student_id, working_days, present_days) — attendance box "entered" (T3.6, D-114); marksheets print through `marksheet_print()` (published results only, audited)
- `certificates` (kind: character|transfer, certificate_no from Number Series, student_id, issued_on, issued_by, reason, snapshot jsonb, status: issued|void, void_reason) and `certificate_prints` (reprint history) — T3.7, D-115
- `year_end_runs` (fiscal_year_id, academic_year_id, readiness jsonb, plan jsonb, result jsonb, reason, run_by, run_at; one per fiscal year) and `promotion_overrides` (academic_year_id, student_id, action promote|stay|passed_out, to_class_id, reason) — T3.9, D-117
- `new_year_setups` (from_academic_year_id, to_academic_year_id, sections text[], counts jsonb, run_by, run_at) — report of what was copied (T3.9b, D-118); `calendar_events.copied_from` marks holiday drafts

### 4.9 Inventory, purchases, sales, operations
- `suppliers`, `purchases` (purchase_no, supplier_id, date, total, status) + `purchase_lines`, `supplier_payments`
- `inventory_items` (name, category, has_variants), `item_variants` (item_id, label e.g. size, purchase_price_paisa, sale_price_paisa, reorder_level)
- `stock_movements` (variant_id, kind: in|out|adjust|opening, qty, ref_type, ref_id, reason) — stock never goes negative
- `sales` (sale_no, date, buyer_kind: student|other, student_id, buyer_name, mode: cash|on_account, total, journal_entry_id) + `sale_lines`
- `transport_routes`, `local_addresses` (lookup used for address suggestions)
- `reminder_templates` (school_id pk, template) and `collection_reminders` (student_id, amount_paisa, channel whatsapp|copy, reminded_at, reminded_by; insert-only) — T4.3, D-124; read through `outstanding_list()`, `reminder_log_list()`, `reminder_context()`
- `messages`, `message_recipients`, `events`, `outbound_messages`, `sms_settings`, `sms_announcements`, `sms_opt_outs`, `portal_settings`, `portal_otps`, `portal_sessions`, `portal_login_attempts`, `sms_mock_outbox` (Phase 5)

### 4.10 Boarding (Phase 6, D-133 to D-138)
- `hostels`, `hostel_rooms`, `hostel_beds`, `hostel_wardens`, `student_hostel` (allocations and history; one active bed per student and one active student per bed) — T6.1; the Hostel and Mess fee lines are ordinary `student_fee_plan_lines` (transport pattern).
- `hostel_night_attendance` (one mark per student per night) — T6.2; offline batches in `attendance_sync_batches` (kind `night`).
- `mess_plans`, `student_mess`, `mess_menu`, `laundry_logs` — T6.3 (the planned `mess_attendance` was not built: owner chose a weekly menu only).
- `outpasses` (the planned `leave_requests`), `guardian_visits` — T6.4.
- `health_staff`, `health_visits` (the planned `health_records`; restricted: no read grant for app users, every read is a logged function) — T6.5.
- Wardens and health staff are not app roles: `get_me()` says `isWarden` / `isHealthStaff`, the database checks every read and write.

## 5. Posting flows (all via Postgres functions)

| Event | Function | Journal |
|---|---|---|
| Student opening balance | `post_opening_balance` | Dr Student Receivable / Cr Opening Balance Equity |
| Opening cash, bank, supplier payable, stock, employee balance | `post_opening_balance` | against Opening Balance Equity |
| Dues generated (month end) | `generate_dues` | Dr Student Receivable / Cr Fee Income (per head) |
| Student receipt | `collect_payment` | Dr Cash or Bank / Cr Student Receivable |
| Concession at payment | inside `collect_payment` | Dr Concessions Allowed / Cr Student Receivable |
| Journal receipt | `post_journal_receipt` | Dr Cash or Bank / Cr Income head |
| Expense/payment voucher | `post_voucher` | Dr Expense head / Cr Cash or Bank |
| Purchase (bill) | `post_purchase` | Dr Inventory or Expense / Cr Supplier Payable; stock in |
| Supplier payment | `post_supplier_payment` | Dr Supplier Payable / Cr Cash or Bank |
| Sale on account | `post_sale` | Dr Student Receivable / Cr Sales Income; stock out |
| Cash sale | `post_sale` | Dr Cash or Bank / Cr Sales Income; stock out |
| Adjustment | `post_adjustment` | Dr Fee Adjustments / Cr Student Receivable (or the reverse); reason required |
| Employee advance | `give_advance` | Dr Employee Advances / Cr Cash or Bank |
| Salary run verified | `verify_salary_run` | dated the last day of the BS month: Dr Salary Expense (earned + one-time earnings) / Cr Salary Payable (net) / Cr Employee Advances (recovery) / Cr Statutory Payable |
| Salary paid | `pay_salary` | Dr Salary Payable / Cr Cash or Bank |
| Founder capital in / withdrawal | `post_founder_entry` | Dr Cash or Bank / Cr Founder Capital; Dr Founder Drawings / Cr Cash or Bank |
| Reversal | `reverse_entry` | exact opposite lines; original marked reversed |
| Fiscal year close | `close_fiscal_year` | close income and expense to Accumulated Surplus; lock the year |

All functions: check the caller's role from `auth.uid()`, accept an `idempotency_key` where relevant, write the audit log, run in one transaction. Reversal and adjustment functions require a reason and are open to Accountant and Owner (D-027).

## 6. Caching policy

The goal is fewer database calls and a fast UI on slow PCs. This is client-side caching with TanStack Query (works with any database).

| Data | Examples | staleTime | Rule |
|---|---|---|---|
| Master (rarely changes) | classes, sections, subjects, fee heads, grade scales, settings | 15–30 min | Invalidate on any change to it |
| Lists | students, employees | 30–60 s | Paginated; invalidate on create/update |
| Operational | today's attendance, today's collection | 0–15 s | Refetch on focus |
| Money-critical | dues of a student, ledger balances, salary run | 0 (always fresh) | Never show stale balances |

Other rules:
- Query keys include `school_id`, role-relevant filters and page.
- Server responses for master data may use `Cache-Control: private, max-age=60, stale-while-revalidate=300`.
- Service worker caches the app shell and static assets only.
- After a mutation, invalidate the affected keys; never patch money values optimistically.

## 7. Dates and money utilities

- `lib/money.ts`: `toPaisa("1250.50") → 125050n`, `formatRs(125050) → "Rs. 1,250.50"`, `sumPaisa`, `allocate(total, parts)` (distributes remainder paise deterministically).
- `lib/dates-bs.ts`: `adToBs`, `bsToAd`, `bsMonthRange(year, month)`, `currentBsMonth()`, `todayBs()`, `isValidBs`, `bsDaysInMonth`, `formatBs(date, "YYYY MMMM DD")`, `formatAd`. Timezone `Asia/Kathmandu`. Data in `lib/dates-bs-data.ts`: 2000 Baisakh 1 to 2083 Chaitra 30 (1943-04-14 to 2027-04-13 AD); outside dates throw (D-060).
- `lib/format.ts`: `formatRs`, `formatCount` (lakh-crore grouping). `lib/money.ts` also has `mulDivRound` (half up once, PRD §6.1).

## 8. Environments

| Env | Database | Data |
|---|---|---|
| Development | hosted Supabase dev project, free tier, linked with the Supabase CLI (no Docker; D-059) | fake seed only |
| Staging | separate Supabase project | fake data only |
| Production | paid plan or VPS Postgres (D-013) | real data; daily backups |

Migrations are forward-only SQL files in `/supabase/migrations`; CI applies them to a clean DB and runs the test suite.

## 9. Performance targets

- First load JS per route under ~250 KB gzipped where possible; lazy-load charts, PDF and Excel export code.
- All list queries paginated with indexes on `(school_id, ...)` filter columns.
- Attendance read/write per class in one request (bulk upsert).
- Reports run as SQL views/functions, not by loading rows into the browser.

## 10. Opening balances and import

The school starts fresh (no history import) and enters opening balances; the import tools still exist (D-023).
- CSV importers (students, employees, opening balances) with a column-mapping step, dry-run and a downloadable error report.
- **Opening balances wizard:** cash in hand, each bank, student dues (also entered per student on the admission form), supplier payables, employee advances/balances, inventory stock, founder capital. Each becomes a dated entry against Opening Balance Equity; the accountant reconciles totals before go-live.
- Student numbers can be imported as given; the importer checks uniqueness and never reuses a number.

## 11. Observability

- Structured server logs without personal data.
- Error tracking service optional (check privacy terms first); never send student data.
- Health endpoint `/api/health` (DB reachable).

## 12. External integrations (SMS)

Decision D-016: a school connects an SMS provider later through its API; no feature code changes.

```ts
interface SmsProvider {
  send(msg: { to: string; text: string; ref: string }): Promise<{ providerId: string; status: "queued" | "sent" | "failed" }>;
  parseDeliveryReport?(req: Request): Promise<{ ref: string; status: "delivered" | "failed"; reason?: string }>;
  getBalance?(): Promise<{ credits: number }>;
}
```

- **Adapters:** one generic HTTP adapter (configurable URL, method, headers, body template with `{to}`, `{text}`, `{sender}`) plus named adapters added when a provider is chosen.
- **Config:** `sms_settings` per school (provider key, api_url, sender_id, encrypted api_key, is_enabled). Only the Owner can edit; the API key is write-only and never returned.
- **Queue:** `outbound_messages` (recipient, text, purpose: announcement|reminder|otp|test, status: queued|sent|delivered|failed only forward, attempts, error text, idempotency key, provider message id). A worker (`POST /api/v1/sms/worker`, called every minute with the cron secret) sends queued rows with leases, retry, backoff and per-school daily and per-minute caps (D-129).
- **Delivery reports:** `POST /api/v1/webhooks/sms/:hook` (the school's webhook id), HMAC-signed with the school's secret, 5-minute replay window; updates `outbound_messages` forward only.
- **Key storage:** the API key and webhook secret are encrypted by the app (AES-256-GCM, `SMS_ENCRYPTION_KEY`) before they reach the database; the database never holds them in plain text.
- **Disabled state:** when no provider is enabled, SMS features show "SMS not configured"; in-app messages still work.
- **Privacy:** message logs keep minimal text; OTP codes are stored hashed and never logged.

## 13. Configuration system (D-021)

- **Registry:** `src/config/settings.ts` lists every setting: key, type (Zod schema), default, label, help text, group, and whether it is money-affecting. Code reads settings only through `getSetting(schoolId, key)`; defaults come from the registry (PRD §6.4).
- **Storage:** `school_settings` (school_id, key, value jsonb, effective_from, changed_by, changed_at). Reading a setting returns the row with the latest `effective_from` that is not in the future; no row means the registry default.
- **Effective dating:** money-affecting settings (receipt format, fee rules, salary basis, statutory components) apply from the date they are saved forward. Posted receipts, generated dues and approved salary runs are never recalculated; a run reads the setting as of its period.
- **Receipt numbering:** format template `{prefix}-{fy}-{seq}` with configurable prefix, year part, padding and reset rule; the sequence counter stays gap-free (ARCHITECTURE §4.5).
- **UI:** one Settings area grouped by topic (Fees, Salary, Attendance, Numbering, Grading, General). Owner only; each save is audited with before/after.
- **Tests:** unit tests for default resolution and effective dating; a test that no module hard-codes a configurable value.
- Built in T1.4 (D-078): `resolveSettings()` fills defaults; the database stores one row per key per day of change (`effective_settings(school, date)`); `GET /me` carries the school's settings for the middleware; the login screen reads them through `login_settings()`.

## 14. Unstable network and offline support (D-022, D-024)

**Tiers**

| Tier | Features | Offline behaviour |
|---|---|---|
| 1 | Student attendance, employee attendance, marks-entry drafts | Saved in IndexedDB queue, synced when online |
| 2 | Rosters for the user's own classes, own attendance report | Read-only cache with "last updated" time |
| 3 | Fees, vouchers, sales, salary, users, settings, reports | Online only; clear error; safe retry |

**Resilient request wrapper `apiFetch`** (T0.7): timeout (about 15 s), automatic retry with backoff for GET and idempotent requests only, `Idempotency-Key` generated per money action and reused on retry, error messages in plain language, and offline detection that reflects in the UI.

**Draft protection:** every form autosaves non-sensitive typed values to sessionStorage (D-069) and restores them after a failed submit or reload; cleared on success and when the tab closes.

**Offline queue (Tier 1)**
- Library: a small IndexedDB wrapper (for example `idb`), supported by Chrome 109.
- Each saved action gets `batchId` (uuid) and `clientMarkedAt`; the queue shows status: pending, syncing, synced, conflict, failed.
- Sync runs on reconnect and on app focus; one batch at a time; retries with backoff; safe to repeat because the server dedupes by `batchId`.
- Conflict rule for attendance (unique per student and date): the server applies the row only if `clientMarkedAt` is newer than the stored `marked_at`; otherwise it skips the row and returns it in `conflicts[]` so the teacher sees "Owner already changed this". Marks are rejected if locked, with a clear message.
- Server remains the authority: RLS and role/scope checks run at sync time, not when queued. A teacher who lost the class assignment gets the batch rejected.
- A session that expired offline keeps the queue; the user logs in online and sync continues for the same user only.
- **As built (T2.2b, D-101):** IndexedDB `schoolflow-offline` (stores `queue` keyed by `batchId`, `pack` keyed by user id) through `idb`. The queue covers the teacher's student marks; the office's employee marks stay online but send `batchId` too. A second Save of the same section and day merges into the unsent item. Rows last marked by the same user never conflict with themselves. A batch refused with 403/409/422 becomes `failed` with the reason (Try again / Discard on Pending Sync); network errors and 5xx retry with backoff 5 s doubling to 5 min; 401 waits for the next sign-in. Batch ids are kept in `attendance_sync_batches` (service role only). The edit window is judged at sync time (server clock).
- **Two devices of one user (D-148):** each browser profile makes a random device id once, in its own IndexedDB database `schoolflow-device` (logout, the page cache and the queue database never clear it; when IndexedDB is blocked the id lives in memory for the session and Pending Sync says so). Queued saves and online Saves send `deviceId`; `student_attendance`, `hostel_night_attendance` and `marks` keep `client_marked_at` and `device_id` of the save that wrote the row (null on rows from before). The server refuses a queued row of the same user from another device when the stored device time is newer (conflict `other_device`). The online Save sends no device time and always applies. Pending Sync warns when the device clock is more than 10 minutes off the server's `Date` header (`watchServerClock` in `apiFetch`).
- **Service worker (T7.2, D-140):** `public/sw.js` caches static files (cache-first) and the last copy of the offline pages (`/attendance`, `/boarding/hostel`, `/academics/marks`, `/sync`, network-first) so they reload offline; any other page offline shows `/offline.html`; `/api` and Next.js data requests are never cached; the page cache is deleted on logout. Registered in production builds only.
- **Order (T7.2, D-140):** the queue sends strictly oldest first (a save in its backoff holds back newer ones), and a Save made while older saves of the same sheet wait on the device goes into the queue behind them — the server applies a user's own marks whatever their age, so this order is what stops an older save overwriting a newer one.

**Offline pack** `GET /me/offline-pack` returns only what the user needs offline: ids, names and roll numbers of students in the sections they are class teacher of today, the student attendance types, today's date, and (T3.4, D-112) the subject teacher's exam subjects in open exams with their components and section rosters. No salary or financial data is ever included. It is refreshed on every app load and reconnect, kept for the signed-in user only (another user's pack is removed) and cleared on logout.

**Security of local data** (see SECURITY.md): minimal fields, cleared on logout after sync (warn if unsynced items exist), never on shared PCs without logout, browsers may clear storage for sites unused for a while (iOS especially), so the queue is for hours or days, not weeks; installing the PWA to the home screen reduces that risk.

**Low-bandwidth rules:** small JSON, gzip/brotli, paginated lists, lazy-loaded heavy code (charts, Excel, PDF), no auto-polling more often than needed, skeleton loaders instead of spinners that block the page.

**UI:** connection indicator in the top bar (Online / Offline / Syncing / N pending), a Pending Sync screen, and a warning on logout when items are unsynced (DESIGN.md §10).

**Not in scope:** offline money posting, offline login for a new user, full offline editing of master data.

## 15. Styling architecture (D-031)

- **One source of truth:** `src/styles/theme.css` defines CSS variables for everything visual: three colours (primary, neutral scale, alert), one font stack, a small type scale, radius, spacing, shadow. Changing a value there changes the whole app.
- **Tailwind mapping:** `tailwind.config` maps semantic names to those variables (`bg-primary`, `text-ink`, `border-line`, `text-alert`, `bg-surface`). Components use only these semantic classes.
- **Limits:** maximum 3 colours (Primary, Neutral, Alert; tints and shades allowed, white counts as Neutral), one font family, base font 14 px, regular weight except the page title and money totals, no decorative headings or paragraphs.
- **Enforcement:** a test fails the build if source files outside `theme.css` contain hex or rgb colours, arbitrary Tailwind colour values (`[#...]`) or font-family declarations.
- **Responsive:** three layout targets: large (1024 px and up), medium (640-1023 px), phone (below 640 px). Tables become stacked rows on phone. Use Tailwind breakpoints only.
- **Font:** one family, self-hosted as a Latin-only subset (no external font CDN; cached by the service worker) with a system-font fallback. Changing the family is a one-line edit in `theme.css`.
- **Print:** A4 print rules live in `src/styles/print.css`, using the same variables.

## 16. Year-end rollover (last days of Chaitra)

1. Finalise and publish yearly results (terminal results are already verified).
2. `POST /year-end/preview`: each student gets a proposed outcome: passed, move to the next class; failed, stay in the same class. The Principal can override with a reason.
3. Take a backup snapshot, then run promotions only after explicit confirmation. Class history is written, new class, section and roll numbers are set for the new academic year, and a `year_end_runs` record keeps the steps.
4. Fiscal close by the Accountant: confirm every Day Book is closed, run `close_fiscal_year`. Each student's outstanding dues carry forward (`dues.brought_forward_from`) as the opening position of the new year; income and expense accounts close to Accumulated Surplus.
5. The new fiscal and academic year opens on Baisakh 1; receipt counters restart for each series.
6. Everything is audited. Rehearse on fake data (T3.9) before the real run.

### 16.1 Readiness checks
`GET /year-end/readiness` returns blocking checks: every Day Book closed, every salary run verified, yearly results published, trial balance balanced, student dues total equal to the Student Receivable account. Warnings (not blocking): pending leave applications, stock count not adjusted. The fiscal close button stays disabled while a blocking check fails.

### 16.2 New-year setup copy (D-037)
After the new academic year exists, a wizard copies into it from the previous year: `fee_structure_lines`, `student_fee_overrides` and still-valid `concessions`, `class_subjects` with `class_subject_components`, `class_teachers`, `class_routines`, weekly offs; previous holidays are created as inactive drafts. Rules: the user picks sections, sees counts in a preview, runs it, and gets a report (`new_year_setups`). Existing rows are never overwritten (matched by natural keys), so a second run changes nothing. Copied rows are independent of the old year. Fee sections need Accountant or Owner; academic sections need Manager or Owner.

### 16.3 Corrections after close (D-034)
A closed fiscal year is locked. `reverse_entry` refuses an entry of a closed year (`CLOSED_PERIOD`). `post_adjustment` accepts it but dates the adjusting entry in the open year, requires a reason and stores `prior_year_ref`. Reports show such entries under "prior-year adjustments"; closed-year reports never change.

## 17. Cut-over helpers for a mid-year start
- **Opening balances:** section 10.
- **Number series:** the Numbering screen sets the next number of each series so numbering continues from the old software (D-035).
- **Earlier terminals:** `POST /imports/marks` imports marks of terminals already held; if only totals exist the exam uses one total component per subject; rows are flagged `source = imported` and locked (D-036).

## 18. Year handling and back-dated entries (D-038, D-039, D-040)

**Year resolution.** `fiscal_year_for(date)` and `academic_year_for(date)` decide the year of every entry, due, attendance row and exam. There is no global "selected year" in the session. The current year is the one containing today's BS date. The top-bar **View year** selector only changes what reports and lists show; a closed year opens read-only.

**Two years can be open at once.** Year status: `draft` → `open` → `closed`. A draft year turns `open` on its start date automatically. The old year stays `open` after Baisakh 1 until the Accountant runs the fiscal close, so Chaitra-dated and Baisakh-dated entries are accepted side by side.

**Auto-creation (never block).** (Built in T1.4 without cron: `ensure_years_today()` runs when an Owner or Accountant opens the app, D-078.)
1. A daily scheduled job creates the next fiscal and academic year as `draft` when today is within 15 days of the current year's end (setting `next_year_create_days`, default 15) and no next year exists. Owner and Accountant get a notice: "Next year created as draft; it opens on Baisakh 1."
2. Safety net: if any posting, dues run, attendance save or exam creation needs a year that does not exist yet, `fiscal_year_for(date)` creates it on the spot with the standard dates (Baisakh 1 to the end of Chaitra from the BS calendar).
3. Number counters are created per fiscal year on first use; a new year starts at the configured start value (D-035).

**Fallbacks until the new-year setup is done (flagged on screen).**
- Fees: if the new year has no fee lines, dues use the previous year's lines; a banner asks the Accountant to run the new-year setup.
- Classes, sections, teacher mapping, routine, weekly offs: continue from the previous year. Students keep their class until promotions are run; promotions may be run late and take effect from Baisakh 1. Attendance rows store `class_id` and `section_id` as of the day they were marked, so late promotions do not rewrite history.
- Holidays: drafts must be confirmed; weekly offs carry over.

**Balance continuity.** Balance-sheet accounts (cash, banks, student receivable, supplier payable, employee balances, stock) are continuous. A year's opening position is computed from entries before its start date, so a back-dated entry into the old year updates the new year's opening automatically. Only income and expense restart; the fiscal close posts their closing entry to Accumulated Surplus dated the last day of the old year.

**Back-dated entries.**
- Every posting endpoint takes `entryDate` (default today). If it is earlier than today a `reason` is required (setting `backdating_requires_reason`, default on); an optional setting limits how many days back.
- Open fiscal year: accepted. Cash or bank effect on a **closed day**: refused (`DAY_CLOSED`); date it today, or the Owner reopens the day. Non-cash effects (credit purchase, dues, adjustments) are allowed on closed days while the year is open.
- Purchases carry `bill_date` (the supplier's date) and a posting date. A credit purchase posts on the bill date. The cash or bank payment is a separate supplier payment dated when it is paid, so closed days are not disturbed.
- Closed fiscal year: the entry is posted in the open year with `prior_year_ref` and the original date kept in `bill_date` / narration; reports show it under prior-year items. The old year's closed reports never change.
- A salary run for the last month of an old year posts on that month's last day while the year is open; once closed, it posts as a prior-year item in the open year.

**Year-end timing.** The Accountant closes the old year only after pending bills, salary and adjustments are in; the readiness checks (section 16.1) guard the close, not the calendar.

### 18.1 Year-end reminders (D-041)
- **Window:** from `year_end_reminder_days` (default 15) before the fiscal year's last day until the year is closed. Both numbers are settings.
- **Data:** `GET /year-end/readiness` returns `daysLeft`, `yearEnded`, and a list of items `{ key, label, roles, severity: blocking|warning, status: done|pending, count, link }` computed live, so a reminder disappears as soon as its work is done.
- **Banner:** on every page for Owner, Manager and Accountant: "Fiscal year ends in N days. M items pending." It turns to the alert colour in the last 3 days. After the year ends it says "Old year still open. Close it after pending bills are in." and stays until the fiscal close.
- **Popup (non-blocking):** opens on the first login of each day in the window (every login in the last 3 days). It shows only the items that concern the user's role and are still pending, each with a link, plus "Open checklist" and "Remind me tomorrow". When everything is done it says so and, for the Accountant and Owner, offers the fiscal close. A snooze lasts until the next day and is stored per user (`user_reminder_state`).
- **Role content:**
  - Accountant: Day Books closed, dues generated and collected, salary run verified and paid, purchases and bills entered, stock counted, employee attendance complete, trial balance balanced.
  - Manager (Principal): student attendance complete, leave applications decided, marks verified, yearly results published, promotion preview reviewed, new-year setup ready.
  - Owner: everything above.
  - Teacher: a small banner only when their own class has attendance days still unmarked.
- Reminders never block daily work (D-039); only the fiscal close and the promotion run are gated by the blocking items.

## 19. Login and accounts (D-042, D-043, D-044)

**Identifier.** The login box takes `identifier` and `password`. If the identifier contains `@` it is treated as an email, otherwise as a username (lowercased, unique per school). A user without a real email gets an internal placeholder address that never receives mail: `<username>.<first 12 hex of school id>@no-email.schoolflow.invalid` (D-074); `profiles.email` stays null. The placeholder is never shown in the UI.

**Sessions.** Supabase Auth issues the session cookie; 12-hour absolute limit and 60-minute idle logout on shared PCs (settings), enforced with two httpOnly clock cookies plus a browser idle timer (D-075): by `src/middleware.ts` for pages, and for `/api/*` by the route guard, which runs the request's only `get_me()` and also checks two-factor, the password change and the role (D-161; the middleware checks only CSRF and the sign-in on APIs). `GET /me` returns roles, own classes, current years and `mustChangePassword`.

**First login and resets.** When the Owner creates a user or resets a password the system generates a temporary password, shows it once (copy button), and sets `must_change_password`. The route guard sends that user to the change-password screen and opens nothing else until it is done; then it clears the flag and records `password_changed_at`. Self-service reset: `POST /auth/forgot-password` sends an email link only to users who have a real email; it always answers the same message so it cannot be used to discover accounts.

**Lockout.** `login_attempts` (kind, key, ip, at, success, blocked) and `login_locks` (D-073). Defaults: 5 failed attempts within 15 minutes lock that account for 15 minutes and slow the IP; both numbers are settings. The Owner can unlock a user at once. Failures and lockouts are audited.

**Two-factor and recovery.** The Owner must enrol a TOTP authenticator before go-live (T7.4). The dashboard warns the Owner if fewer than two active Owner accounts exist. A second Owner can reset the first Owner's two-factor enrolment (server side, audited); the person enrols again at the next login. If no Owner can sign in, the maintainer uses the break-glass runbook (SECURITY §2): verify identity with the school, reset through the admin API, write an audit entry, and tell the school what was done.

**Never:** shared accounts, passwords in chat or email, or showing a stored password again.

## 20. Form field configuration (D-045)

- A registry in code (`src/config/form-fields.ts`) lists every screen and its fields: key, label, type, `core` (locked on) or `optional`. Optional fields default on.
- `form_field_settings` stores overrides per school. `GET /form-config/:screen` returns the merged list; forms render from it; the API validator (Zod) is built from the same list so a hidden field is neither shown nor accepted, and a required flag is enforced on the server.
- Optional data columns are real nullable columns (not JSON) so reports and imports work. Switching a field off hides it in the form, list, print and import template only; data stays.
- The Configure button opens a modal with a checkbox and a required toggle per field. It is permission checked and audited.
- Built in T0.8b (D-076): registry areas people/academic/money/admin decide who configures; `save_form_field_settings()` (service role) saves and audits; `buildRecordSchema()` and `visibleValues()` in `src/modules/form-config/field-config.ts` are the validator and the read filter every form task reuses; UI parts in `src/components/form-config/`.

## 21. Reports toolbar and pagination (D-046, D-047)

- `lib/dates-bs` exposes `resolvePreset(preset, today)` returning `{from, to}` in AD for Today, Yesterday, This month, Previous month, Q1-Q4 and This year of the BS fiscal year. The `ReportToolbar` component holds preset, custom range, search and page size, and keeps them in the URL.
- Lists use `?page&pageSize` (offset) for small tables and `?cursor&limit` (keyset on `(date, id)`) for ledger lines, receipts, attendance and audit. Every list endpoint returns `{ rows, total?, nextCursor? }`. Totals and subtotals are SQL aggregates over the whole filter.
- Indexes: every paged table has an index matching its default sort and filter (`school_id, date, id`). Async select endpoints take `q` and return at most 20 rows. Exports and bulk prints run in chunks of 200 rows.
- DataTable (T0.4) implements paging, sort and loading state; no screen may bypass it.
- **Reports part 1 (T4.4a, D-125):** `src/modules/reports/registry.ts` defines each report (database function, roles, filters, columns, totals) for the API (`/api/v1/reports/:name`, JSON and CSV parts), the screen `/reports/view/:name` and the print `/reports/print/:name`. Every report is `report_<name>(from, to, filter jsonb, limit, offset)`; the registers and the range Day Book read one internal list, `report_documents()`, built with the Day Book's rules, so they always agree.

## 22. Bills and attachments (D-051, D-052)

- `fee_bills` (school_id, bill_no from its own series, student_id, bs_month, due_date, total_paisa, status). Generated from dues in one idempotent function; posts nothing. Print-all renders one A4 page per bill in chunks.
- Attachments: browser shrinks images, uploads through a signed upload URL to a private bucket, record in `attachments`; download by signed URL valid for minutes; allow-list of image/PDF; 2 MB and 3 files per record.
- Subject, class_subject, route and stop shapes (D-049, D-050): `subjects(type, language, exam_type, theory_full, theory_pass, practical_full, practical_pass, credit_theory, credit_practical)`; `class_subjects(... override columns, periods_per_week, is_optional)`; `student_optional_subjects(student_id, class_subject_id)`; `transport_routes(vehicle_no, driver_name, driver_phone)`; `route_stops(route_id, name, ward, municipality, fee_paisa, sort_no)`.
