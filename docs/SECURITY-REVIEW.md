# Security review (T7.4)

Date: 2026-11-28 · Branch `phase6-hostel` · Reviewer: the agent, with local checks only. The
owner repeats the items marked **Owner** on the hosted project before go-live. Decision: D-142.

## Pre-go-live checklist (SECURITY §10)

| # | Item | Status | Evidence |
|---|---|---|---|
| 1 | RLS on every table; role matrix tests pass | Done (local) | `scripts/tests/migrations-rls.test.ts` (every `create table` has `enable row level security`); `supabase/tests/rls_platform.sql` (allow-list of functions callable by app roles); role matrices `role_matrix.sql`, `phase3_role_matrix.sql`, `phase4/5/6_hardening.sql`; 69/69 DB test files pass on local PostgreSQL 16. **Owner:** `pnpm db:push` then `pnpm db:test` on the hosted project. |
| 2 | No service-role key in client bundle | Done (local) | Lint rule: `@/lib/supabase/admin` cannot be imported by client code (T0.2); new `pnpm check:secrets` scans `.next/static` for server-only secret values, the service-role variable name and decoded `service_role` tokens: "No server-only secret in 464 browser files". **Owner:** run `pnpm build && pnpm check:secrets` on the server with the real environment. |
| 3 | Owner 2FA enabled; password policy active | Built; **Owner** to enrol | Authenticator-app (TOTP) two-factor, enforced in the database: an Owner's session below aal2 gets no school from `auth_school_id()`, so every RLS policy and read function returns nothing (`two_factor.sql`, 65 checks); the app sends them to /two-factor. Password policy (10+ chars, common list, not the username) since T1.2. **Owner:** in Supabase > Authentication > Multi-Factor, keep TOTP enabled; each Owner signs in once and scans the QR code. |
| 4 | Rate limits on login/OTP verified | Done (local) | Login: 5 failures / 15 min lock + per-IP count (`auth_login.sql`); wrong two-factor codes count the same and lock the login too (`two_factor.sql`); forgot password limited (`auth_login.sql`); portal OTP: expiry, single use, attempts, per phone and per IP (`student_portal.sql`). Supabase's own Auth rate limits apply on top. |
| 5 | Security headers verified in production | Built; **Owner** to verify on the domain | CSP with a per-request nonce (`script-src 'self' 'nonce-…' 'strict-dynamic'`, no eval, `object-src 'none'`, `frame-ancestors 'self'`, `form-action 'self'`, `upgrade-insecure-requests`), HSTS (2 years), nosniff, Referrer-Policy, X-Frame-Options, COOP, Permissions-Policy; no `X-Powered-By`. Checked on a local production build: headers present; /login, /forgot-password, /portal render and accept input in Chromium with **no CSP violation** (every page is rendered per request so the nonce is on every script). **Owner:** `curl -sI https://<domain>/login` after deploy; securityheaders.com grade A. |
| 6 | Reconciliation checks pass on migrated data | Waits for T7.3 data | `reconciliation()` and `cutover_readiness()` (T7.3) on the real openings. |
| 7 | Backup restore drill completed and timed | Done locally (T7.1); **Owner** on hosted | `pnpm backup:drill` (docs/BACKUP.md) on local PostgreSQL; repeat against the production project with the age key. |
| 8 | Demo accounts and seed data removed from production | Checked by `cutover_readiness()` | The readiness list shows a Problem while a `@demo.school` login or the demo school exists (T7.3). |
| 9 | `pnpm audit` has no high/critical issues | Done | `pnpm audit`: "No known vulnerabilities found" (2026-11-28). |
| 10 | Audit log verified for money, salary and role changes | Done (local) | Money: `ledger_core.sql`, `dues_receipts.sql`, `corrections.sql`; salary: `salary.sql`; roles and accounts: `account_access.sql`; two-factor enrolment, verification, wrong codes, resets and break-glass: `two_factor.sql`. |
| 11 | Privacy/legal review recorded | **Owner** | Individual Privacy Act, 2018: confirm consent, retention and breach handling with a local lawyer; record in DECISIONS.md. |
| 12 | Staff trained on password handling and shared-PC logout | **Owner** (T7.6) | Training session; logout clears the offline queue and page cache (T7.2). |

## T7.4 Done-when

- **Owner two-factor enrolled** — built and enforced; the owner enrols on the hosted project.
- **A second Owner created** — Account Access > Add login with role Owner; the dashboard and
  the cut-over checks warn while only one Owner is active (D-077, D-141).
- **Break-glass runbook written and tested on a copy** — `docs/BREAK-GLASS.md`; database and
  script parts tested locally; the full drill on a restored copy is in its drill table.

## Findings and fixes in this review

1. **CSRF (SECURITY §6) was not enforced** beyond SameSite=Lax cookies: a page on a sibling
   subdomain counts as same-site. Fixed: the middleware refuses a POST/PUT/PATCH/DELETE to
   `/api` whose `Sec-Fetch-Site` is not `same-origin` (or, for older Safari, whose `Origin`
   is not our host); server-to-server calls (SMS webhook, worker) send neither header and
   check their own secret.
2. **No security headers** were set. Fixed (item 5).
3. **Two-factor existed only as a reset button.** Fixed: enrolment, verification, lockout,
   audit, database gate (item 3). Reset two-factor now also works for a non-Owner who chose to
   enrol (an Accountant).
4. **offline.html used a `javascript:` link.** Replaced with a plain reload link.

## Notes

- A session token alone no longer opens data for an Owner: someone with the Owner's password
  who calls the Supabase API directly with the public key gets nothing until the code is
  entered (aal2). Users who enrolled through the app are held to the same rule.
- Service-role writes always take the actor from the session after these checks (route
  guard refuses everything but the two-factor routes until aal2).
- Cost: the RLS helper reads one extra column (and the token only for users who need aal2);
  `db:perf` 14/14 pass locally.
