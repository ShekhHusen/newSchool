# SECURITY

Version 0.1. The system holds children's personal data and the school's money. Treat every rule here as mandatory. The permission matrix lives in `docs/PRD.md` §4; this file says how it is enforced.

## 1. Principles

1. Least privilege: users get only the access their role needs.
2. Defence in depth: UI hides, API checks, database (RLS) enforces. The database is the last line.
3. Money integrity: the ledger always balances and posted entries are never edited.
4. Everything important is logged and can be traced to a person.
5. Collect the minimum personal data; keep it only as long as needed.

## 2. Authentication

- Supabase Auth. Users sign in with a **username or email** plus a password (ARCHITECTURE §19). Strong password policy (min 10 chars; block common passwords).
- Passwords created or reset by the Owner are temporary: shown once, and the user must set their own on the first login before anything else opens.
- Users with a real email can reset their own password by email link (same reply for every input, rate limited); users without one ask the Owner.
- Lockout (D-153): 5 failed attempts in 15 minutes **from one IP** lock that account **from that IP** for 15 minutes (settings); from a known place (the account signed in from that IP in the last 30 days, e.g. the school's Wi-Fi) the lock comes after 10. With no trusted IP (`unknown`) there is no IP lock. Account-wide, from the 5th failure each further check waits 1, 2, 4 … up to 60 seconds ("Wait N seconds"; known places exempt). The Owner can unlock (every place at once) and sees where a user is locked (IP start only); every failure and lockout is audited.
- Owner accounts must enable TOTP two-factor authentication (built in T7.4, D-142: enforced in the database — an Owner's session below aal2 reads nothing). Accountant strongly recommended; once enrolled the same rule applies. Five wrong codes **through the app** lock the login like wrong passwords; direct calls to Supabase Auth are limited only by Supabase's own rate limits (GO-LIVE §1 "Supabase Auth limits", D-155).
- Login and password-reset endpoints are rate limited; lock out or delay after repeated failures.
- Client IP (lockout, rate limits, audit): only from the header written by the configured proxy, `TRUSTED_PROXY` = `vercel` or `nginx` (D-152). Unset means every request is `unknown`; a client-sent `X-Forwarded-For` never chooses the IP.
- Session timeout: 12 hours absolute, idle logout after 60 minutes on shared school PCs (configurable). Logout clears the session.
- Deactivated users lose access immediately (profile status checked in RLS helpers).
- **Owner recovery:** the Owner needs a real email and two-factor. The school keeps at least two active Owners (the dashboard warns otherwise); a second Owner can reset the first Owner's two-factor enrolment. **Break-glass:** if no Owner can sign in, the maintainer verifies identity with the school (known contact, agreed in the maintenance agreement), resets access through the admin API, writes an audit entry and informs the school. The runbook is `docs/BREAK-GLASS.md` (T7.4; §0 the second-Owner path step by step). No recovery codes (D-157): each Owner enrols the authenticator on two devices (main + a locked backup).
- Student/guardian portal uses OTP with expiry (5 minutes), single use, attempt limit, and rate limit per phone and per IP. Portal users are read-only and see only their own child's data.

## 3. Authorization

**Roles** `owner`, `manager`, `accountant`, `teacher` (multiple per user). Helper SQL functions: `auth_school_id()`, `has_role(role)`, `is_class_teacher(class_id, section_id)`, `teaches_subject(subject_id, class_id)`.

**Row Level Security**
- RLS enabled on every table, no exceptions. A table without policies denies all.
- Every policy starts with `school_id = auth_school_id()`.
- Teacher rules:
  - students: only those in classes/sections where they are class teacher or subject teacher;
  - student_attendance write: only own class/section;
  - employee_attendance: no read of others, no write; self read via `/me`;
  - salary slips, advances: only rows where `employee_id` is the caller's own employee;
  - marks write: only own subjects while unlocked.
- Accountant: financial tables read/write via functions, including reversing and adjusting posted entries (reason required) and closing days; no student academic write.
- Manager: view-only on financial data and salary runs (D-018); write on people and academics.
- Owner: all, including audit logs and reopening a closed day.

**Sensitive writes only through functions.** Ledger, payments, dues, salary, advances, attendance corrections are written by `SECURITY DEFINER` functions that: verify the caller's role from `auth.uid()` (never from a parameter), validate inputs, enforce state rules (e.g. approved run is immutable), write the audit log. Direct INSERT/UPDATE/DELETE on these tables is revoked for application roles. Functions set `search_path` explicitly.

**API layer**: role checks in route handlers are convenience and error clarity; they never replace RLS. Return 404 for records the caller must not know exist.

**Test requirement:** `supabase/tests` contains a role × table/endpoint matrix. Any change to a policy or function must update and pass it. Tests sign in as each demo role and assert both allowed and denied cases.

## 4. Money integrity

- Integer paisa only. Ledger entries must balance (function check + deferred constraint trigger).
- Posted rows are immutable; corrections are reversals or adjustments by the Accountant or Owner with a reason (the Owner can require approval through a setting).
- Receipt numbers are sequential per fiscal year with no gaps (row-locked counter); voids keep the number.
- Closed days reject new **cash and bank** postings; only the Owner can reopen a day, and it is audited. Back-dated entries need a reason (setting) and are logged with the entry date and the real posting time.
- A closed fiscal year is locked: entries in it cannot be reversed or edited; corrections are adjustments dated in the open year, linked to the original and audited.
- Number series can only be raised, never lowered below a used number, so receipt numbers cannot be duplicated.
- Idempotency keys on every money-posting request prevent double posting on retries and double clicks.
- A verified salary run is immutable. The Accountant (or Owner) verifies; reversal needs a reason and is audited.
- Daily reconciliation check (a DB function): trial balance debits = credits; sum of student dues = Student Receivable account; Salary Payable = unpaid slips. Failure is shown on the Owner dashboard.

## 5. Data protection

- All traffic over HTTPS; HSTS enabled in production.
- Secrets only in environment variables; `.env` never committed; `.env.example` has placeholders. The Supabase service-role key is server-only and must not be bundled into client code (lint/test in T0.2).
- Encryption at rest is provided by the hosting database; backups are stored encrypted.
- Minimise personal data: collect only what a feature needs. The admission form includes birth certificate no., IEMIS code and blood group; treat them as restricted: visible only to Owner and Manager, hidden from Teachers, shown to the Accountant only as student number and name, masked in lists and exports unless a report truly needs them, and every view or export of these fields is audited.
- Health-room records (Phase 6) are visible only to Owner, Manager and explicitly designated staff, and every view is logged.
- Offline data (D-022): only names, ids and roll numbers of the user's own classes, plus queued attendance/marks drafts, in IndexedDB. Never salary or financial data. Cleared on logout after sync; the UI warns if items are unsynced. Do not use offline mode on shared PCs without logging out.
- Student and employee photos, attachments (bills, leave papers) and stamp/signature images are stored in private buckets with short-lived signed URLs; type allow-list, 2 MB limit, 3 files per record (D-051). Medical notes and emergency contacts are restricted like the other sensitive student fields (Owner and Manager).
- Form configuration (D-045) can hide fields but never removes the server-side permission checks; saving form settings is audited.
- Logs and error reports contain no names, phone numbers, or amounts tied to people.
- Non-production environments use fake data only. Real data is never copied to development.
- Nepal privacy law applies to personal data of students and staff (Individual Privacy Act, 2018). Confirm obligations (consent, retention, breach handling) with a local lawyer before go-live and record the result in DECISIONS.md.

## 6. Web application security

- Content-Security-Policy, `X-Content-Type-Options`, `Referrer-Policy`, `X-Frame-Options`/frame-ancestors set in Next.js headers.
- All input validated with Zod on the server; output escaped by React; no `dangerouslySetInnerHTML` without a sanitizer and a comment.
- CSRF: same-site cookies, and the middleware refuses state-changing `/api` requests from another origin (`Sec-Fetch-Site` / `Origin`, T7.4).
- File uploads (logo, CSV): type and size allow-list; CSV parsed safely; spreadsheet formula injection prevented by prefixing cells that start with `=`, `+`, `-`, `@` on export.
- Dependencies: lockfile committed; run `pnpm audit` in CI; update regularly; avoid unmaintained packages.
- PWA service worker caches static assets only, never API responses with personal or financial data. Offline data lives in the app's own IndexedDB store limited to the Tier 1/2 items in ARCHITECTURE §14.
- Rate limiting on login, OTP, imports and report exports. Page size is capped at 100 and unbounded list requests are rejected (D-047).

- **Production vs development (D-156):** production runs only `pnpm db:push` (never `db:test`, `db:seed`, `db:reset`). The production flag (set once by `bootstrap_school()`, never cleared) makes `dev_demo_contacts` and `sms_mock_outbox` refuse rows; app users cannot read `dev_demo_contacts`; Cut-over checks the development tables are empty. The demo seed refuses `NODE_ENV=production`, the production flag, any school besides the demo school, and runs where the person did not type the linked project ref. The development project never gets the flag.

- **Scheduled jobs (D-158):** the SMS worker and the daily maintenance accept only GET with `Authorization: Bearer <CRON_SECRET>` (Vercel Cron) or POST with `X-Cron-Secret` (the job's own secret: `SMS_CRON_SECRET`, `MAINTENANCE_CRON_SECRET`), compared in constant time; secrets under 32 characters never match; anything else is 401. Overlapping worker runs never send one SMS twice (claims use `FOR UPDATE SKIP LOCKED` with a 2-minute lease; a run starts no send after 60 seconds and gives unsent rows back). The parent portal stays off until the worker runs every minute (GO-LIVE §1 Vercel item 7).

## 7. Audit logging

- Logged: create/update/delete/reverse/adjust, day closing and reopening, year-end runs, role changes, login success/failure, salary approval, payment, exports of financial/student reports, health record views.
- Each entry: school, user, action, table, record id, before/after (sensitive fields masked where needed), timestamp, IP.
- `audit_logs` is insert-only for everyone, including the Owner. Only the Owner can read it.
- Retention: at least 7 years for financial entries (confirm legal period with the school's accountant). Sign-in rows (`login`, `logout`, `login_failed`, `login_blocked`, `account_locked`) are deleted after 2 years and health room reads after 3 (D-154 Part B); receipt prints and every change row are never deleted. A health file opened again by the same user within 10 minutes writes no second row.
- Login tables (D-154 Part A): `login_attempts` kept 90 days (never under 30, the known place of D-153 needs them); ended `login_locks` deleted 24 hours after they end, active locks never; portal codes and sessions 24 hours after they end, portal attempts after 90 days; daily job `POST /api/v1/maintenance/daily`.

## 8. Backups and recovery

- Production uses a plan with automated daily backups, plus our own nightly logical dump (`pg_dump`) stored encrypted in a separate provider/account. Keep 30 daily and 12 monthly copies.
- Targets: lose at most 24 hours of data; restore within 4 hours.
- Restore drill before go-live (T7.1) and every 3 months: restore into a fresh database and verify the trial balance matches.
- Free-tier databases (which pause when idle and lack automatic backups) are never used for real school data.

## 9. Incident response

1. Contain: disable affected accounts/keys; rotate secrets; if needed, put the app in maintenance mode.
2. Assess using audit logs: who, what, when, which records.
3. Recover from backup if data was damaged; reverse entries if only the ledger was affected.
4. Notify the school owner promptly; follow legal notification requirements.
5. Write a short post-mortem in DECISIONS.md and fix the root cause with a test.

## 10. Pre-go-live checklist (T7.4)

Status and evidence of each item: `docs/SECURITY-REVIEW.md` (ticked = done and verified locally; the owner repeats the hosted checks).

- [x] RLS on every table; role matrix tests pass
- [x] No service-role key in client bundle (check build output)
- [ ] Owner 2FA enabled; password policy active
- [x] Rate limits on login/OTP verified
- [ ] Security headers verified in production
- [ ] Reconciliation checks pass on migrated data
- [ ] Backup restore drill completed and timed
- [ ] Demo accounts and seed data removed from production
- [x] `pnpm audit` has no high/critical issues
- [x] Audit log verified for money, salary and role changes
- [ ] Privacy/legal review recorded
- [ ] Staff trained on password handling and shared-PC logout
