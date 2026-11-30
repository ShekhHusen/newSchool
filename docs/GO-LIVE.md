# Go-live and 30-day support (T7.7)

Version 1.0 · D-145. Owner's choices (2026-11-28): the database on a **Supabase Cloud paid
plan**; the app on **Vercel now**, on the school's own **VPS later**; problems reported
**in the app**; a **daily automatic health check**.

## 1. Production setup (one time, Owner + maintainer)

### Supabase (production project, not the development one)
1. New project on a **paid plan** (daily backups, no pausing), region nearest Nepal
   (Mumbai, `ap-south-1`). Database password in the password manager only.
2. Push the migrations from the `main` branch: `pnpm db:link <ref>` then `pnpm db:push`
   (the Owner runs it; the agent never pushes to a hosted database). **On production only
   `pnpm db:push` ever runs — never `pnpm db:test`, `pnpm db:seed` or `pnpm db:reset`**
   (D-156: tests and seeds write fake rows; the seed scripts now refuse a project with a real
   school or the production flag, and ask you to type the project ref first).
3. `pnpm db:test` runs on the **development** project (and a fresh local Postgres) before the
   push to production, never on production itself. After the bootstrap (step 5) the
   production project carries the **production flag** (`platform_flags.is_production`): its
   development tables refuse rows and Cut-over shows "Development tables are empty". The
   development project must **never** get this flag — only `bootstrap_school()` sets it, and
   it refuses any project that already has a school (the demo school).
   **Year-change check (local only, not part of `db:test`):** `scripts/db-test-at.sh "2027-04-14 00:10"`
   runs every `db:test` file on a throwaway local Postgres whose clock reads that Kathmandu
   time (needs `apt-get install faketime`); run it around Baisakh 1 (Chaitra last day 23:50,
   Baisakh 1 00:10 and noon, Baisakh 2) before go-live.
4. Authentication settings: Site URL = `https://<school domain>`; Redirect URLs add
   `https://<school domain>/api/v1/auth/confirm`; **Multi-Factor: TOTP enabled** (T7.4);
   leave sign-ups disabled (logins are made by the Owner in Account Access).
5. **First Owner** (maintainer, once, on the empty project; keys from the password manager):
   ```bash
   export FIRST_OWNER_SUPABASE_URL=https://<production ref>.supabase.co
   export FIRST_OWNER_SERVICE_ROLE_KEY=...
   node scripts/first-owner.mjs --school "<school's name>" --username <owner> --name "<full name>" --email <real email>   # plan only
   node scripts/first-owner.mjs ... --yes    # makes the school and the Owner; prints a temporary password once
   unset FIRST_OWNER_SERVICE_ROLE_KEY
   ```
   The database refuses when a school already exists (so never on the development
   project). The Owner signs in, sets a password, enrols two-factor, fills Administration >
   Organization, and adds the **second Owner** in Account Access.

### Supabase Auth limits: password and two-factor guessing (security hardening S4, D-155)
**Why this matters.** The app's own limits — 5 wrong passwords per account and IP (D-153) and
5 wrong authenticator codes (D-142) — count only requests that go through the app's routes.
Supabase Auth's own endpoints are public with the anon key that every browser has:
`POST /auth/v1/token?grant_type=password` (password sign-in) and, once a session at aal1
exists, `POST /auth/v1/factors/<id>/challenge` and `/verify` (authenticator codes). Someone
who already knows a password can try codes there **without** the app's counter, and the app
writes no audit row for it. Only Supabase's own settings stop that, so check them before
go-live and again after every Supabase plan change. The menu names below were right when
written; Supabase moves them now and then — look for the same words.

**A. Settings to check on the production project (write the values on the sign-off sheet):**
1. *Authentication > Rate Limits*: note every limit, especially sign-in (password), token
   verification and token refresh. These are **per IP**: the whole school sits behind one
   Wi-Fi / NAT address, so a per-IP sign-in limit must stay above the morning rush (about
   2 × the staff who sign in within the same 5 minutes, e.g. 60 staff → at least 120 per
   5 minutes / per hour as the dashboard counts it). Do not set them so low that the office
   is locked out; do not raise them above the defaults.
2. *Authentication > Multi-Factor*: TOTP **enabled**; note whether a limit on verification
   attempts or on enrolled factors is offered and its value.
3. *Authentication > Auth Hooks*: note whether an **MFA verification attempt** hook and a
   **password verification attempt** hook are available on the school's plan. If they are,
   D-155 (proposed) can make the app's 5-code and per-IP password limits apply to direct
   calls as well; decide with the maintainer.
4. *Authentication > Providers > Email* (password settings): minimum password length **10**
   or more (the app's rule, SECURITY §2), and turn on *leaked password protection* if the plan
   offers it. The app checks passwords on its own screens only; this makes Supabase refuse
   weak passwords set by any other path.
5. *Authentication > Sign In / Providers*: sign-ups **disabled** (the Supabase list above, step 4).

**B. Verify on the development project (never on production, never with a real Owner).**
Use a test user that has an authenticator enrolled (Account Access; scan the QR code with a
spare phone). Keys come from the development project's dashboard; nothing is committed.
```bash
export SB_URL=https://<dev ref>.supabase.co SB_ANON=<dev anon key>
# 1. Password sign-in directly at Supabase (aal1 token):
curl -s "$SB_URL/auth/v1/token?grant_type=password" -H "apikey: $SB_ANON" \
  -H "content-type: application/json" -d '{"email":"<test user email>","password":"<its password>"}'
#    copy access_token into TOKEN; list factors to get the factor id:
curl -s "$SB_URL/auth/v1/user" -H "apikey: $SB_ANON" -H "Authorization: Bearer $TOKEN"
# 2. Wrong codes straight at Supabase until it refuses; note the number and the minutes:
for i in $(seq 1 200); do
  CH=$(curl -s -X POST "$SB_URL/auth/v1/factors/$FACTOR/challenge" -H "apikey: $SB_ANON" \
       -H "Authorization: Bearer $TOKEN" | sed -n 's/.*"id":"\([^"]*\)".*/\1/p')
  CODE=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$SB_URL/auth/v1/factors/$FACTOR/verify" \
       -H "apikey: $SB_ANON" -H "Authorization: Bearer $TOKEN" -H "content-type: application/json" \
       -d "{\"challenge_id\":\"$CH\",\"code\":\"000000\"}")
  echo "$i $CODE"; [ "$CODE" = "429" ] && break
done
```
**Expected:** `422`/`400` for wrong codes, then **`429`** after N tries. Write down N and the
time until codes are accepted again. Then repeat the same loop for wrong **passwords** with
step 1 (expect 429 after the sign-in limit).
- **How to read N:** a 6-digit code is about 1 in 1,000,000 per guess (a little more with the
  clock skew Supabase accepts). With N guesses per hour from one IP an attacker who has the
  password makes about N × 24 × 365 guesses a year; at N = 30 that is roughly 260,000, a real
  chance over months. So: (1) the Owner's password must be strong and private — two-factor is
  the second lock, not the only one; (2) if N per hour is more than about 30, or the 429 never
  comes, mark it **No-go** and take D-155 (hook) before go-live; (3) check *Logs > Auth* once a
  week in the 30-day support (section 3) for many `factors/verify` failures.
- [ ] Rate limits written down: ______________________ N (codes) = ____ per ____ minutes
- [ ] Minimum password length ≥ 10 · leaked password protection: on / not offered
- [ ] Auth hooks available: yes / no — decision on D-155: ______________________

### Vercel (the app)
1. Import the GitHub repository; Production Branch = `main`; framework Next.js; Node 22.
2. Environment variables (Production only; values from the password manager):

   | Name | Value |
   |---|---|
   | `NEXT_PUBLIC_SUPABASE_URL` | the production project URL |
   | `NEXT_PUBLIC_SUPABASE_ANON_KEY` | the production anon (public) key |
   | `SUPABASE_SERVICE_ROLE_KEY` | the production service-role key (server only) |
   | `SMS_ENCRYPTION_KEY` | 32+ random characters (only when SMS is used) |
   | `SMS_CRON_SECRET` | 32+ random characters (only when SMS is used) |
   | `TRUSTED_PROXY` | `vercel` (D-152; also for Preview). Without it `/api/health` answers 503 |
   | `MAINTENANCE_CRON_SECRET` | 32+ random characters, not the SMS one (D-154 daily clean-up) |
   | `CRON_SECRET` | 32+ random characters, different from the two above. Vercel sends it as `Authorization: Bearer …` with every cron call (D-158) |

   Never `SEED_DEMO_PASSWORD` on production.
3. Functions region: the same as Supabase (Mumbai, `bom1`), in Project Settings > Functions.
4. Domain: add the school's domain; Vercel issues HTTPS. Then
   `curl -sI https://<domain>/login` shows Content-Security-Policy, Strict-Transport-Security,
   X-Frame-Options (SECURITY-REVIEW.md item 5).
5. **Plan:** Vercel's Hobby plan is for personal, non-commercial use; check Vercel's current
   terms — a school's production system normally needs the **Pro** plan.
6. Preview deployments of other branches must use the **development** Supabase project's
   variables, never production's (set them for "Preview" separately).
7. **Scheduled jobs (D-158).** `vercel.json` asks Vercel Cron for the SMS worker **every
   minute** (`* * * * *`) and the daily maintenance at **21:23 UTC** (03:08 Nepal time). Vercel
   calls them with **GET** and `Authorization: Bearer <CRON_SECRET>`; without a 32+ character
   `CRON_SECRET` both routes answer 401 and nothing runs.
   - **Pro plan needed:** Hobby allows only daily crons; an every-minute cron needs Pro (check
     Vercel's current plan limits). Crons run on the **Production** deployment only.
   - **Check that it runs:** Vercel > the project > *Settings > Cron Jobs* lists both jobs
     (the *Run* button calls one now); Vercel > *Logs*, filter the path
     `/api/v1/sms/worker`: a `200` line **every minute** (`sms worker: claimed …`). The daily
     job shows once a day (`daily maintenance { … }`). A `401` means `CRON_SECRET` is missing or
     short.
   - **Then disable the GitHub fallbacks** *SMS worker* and *Daily maintenance* (Actions > the
     workflow > ⋯ > Disable workflow). Leaving them on is safe (one SMS is claimed by one run
     only), just extra calls.
   - **Without Vercel Pro:** an external cron (e.g. cron-job.org, free) calling
     `POST https://<domain>/api/v1/sms/worker` every minute with header
     `X-Cron-Secret: <SMS_CRON_SECRET>` (and the daily URL with `MAINTENANCE_CRON_SECRET`);
     keep its secret in that service's settings only. On the VPS later: systemd timers (§5).
   - [ ] **Parent portal stays OFF until the SMS worker runs every minute** (portal codes
     expire after 5 minutes; a 5-30 minute GitHub delay makes them useless). Turn it on in
     Settings > Parent Portal only after: Vercel Logs (or the external cron's log) show the
     worker every minute for a day, and a test code from the portal arrived within a minute.

### GitHub secrets (Settings > Secrets and variables > Actions)
- Backups (T7.1): `BACKUP_DATABASE_URL`, `BACKUP_AGE_RECIPIENT`, `BACKUP_S3_*` — docs/BACKUP.md.
- Daily health check: `HEALTH_APP_URL` = `https://<domain>` (workflow *Daily health check*,
  08:58 Nepal time: /api/health, security headers, last night's backup; a failure sends
  GitHub's failed-workflow notification to the maintainer).
- Daily maintenance (D-154): `MAINTENANCE_URL` = `https://<domain>/api/v1/maintenance/daily`
  and `MAINTENANCE_CRON_SECRET` (the same value as on Vercel). Workflow *Daily maintenance*,
  03:08 Nepal time: login attempts after 90 days, ended login locks after 24 hours, audit
  sign-in rows after 2 years and health reads after 3, expired portal codes / sessions after
  24 hours, portal attempts after 90 days; the run log shows the counts.
- SMS (only when a real SMS provider is set up): `SMS_WORKER_URL` =
  `https://<domain>/api/v1/sms/worker` and `SMS_CRON_SECRET` (the same value as on Vercel).
  The workflow *SMS worker* calls it every 5 minutes as a **fallback only** (D-158: the
  main schedule is Vercel Cron every minute, item 7 above); the Owner's **Process queue now**
  sends at once.

## 2. Timeline

| When | What | Who |
|---|---|---|
| 2–3 weeks before | Production set up (§1); security review items on production (SECURITY-REVIEW.md) | Maintainer, Owner |
| 2 weeks before | Training on the development project (training/README.md); Print Test signed (T7.5) | All staff |
| 1 week before | Cut-over rehearsal on a copy (T7.3, BACKUP.md restore drill) | Accountant, maintainer |
| Chaitra end (cut-off) | Old software closed for the year; its figures and last numbers taken | Accountant |
| Day 0 (Baisakh 1) | Openings imported on production; Cut-over readiness all OK; number series set; demo nothing; logins handed out | Accountant, Owner |
| Days 1–30 | Parallel run (PARALLEL-RUN.md) and support (§3) | Everyone |
| Day 30 | Support review and sign-off (§4) | Owner, maintainer |

**Go / no-go on day 0** (the Owner decides): Cut-over readiness has no Problem; two Owners
with two-factor; last night's backup exists and the restore drill passed; the daily health
check is green; the accountant has signed the print sheet. If any is missing, keep the old
software as the main system one more day and fix it.

**Rollback** (if SchoolFlow cannot be used for a day): the old software stays the main
system for that day; everything is entered in SchoolFlow afterwards (the parallel run
shows what is missing). Data is never deleted: wrong entries are reversed.

## 3. 30-day support

- Once a week: *Logs > Auth* in Supabase for many failed `factors/verify` or password sign-ins (S4 above).

- **Reporting:** anyone presses **Report a problem** (top bar) on the page where it
  happened → SUP-number. Blocking problems: also phone the maintainer.
- **Every morning (maintainer):** the *Daily health check* is green; Administration >
  **Support Requests** (as Owner, or with the Owner) — new ones set *In progress*;
  Parallel Run: yesterday matches.
- **Response:** blocking (someone cannot work): start within 2 school hours, fix or a
  workaround the same day. Normal: within 2 working days. A data mistake is corrected with
  Reverse / Adjust and a reason, never by editing the database.
- **Fixes:** a branch, tests (`pnpm lint`, `typecheck`, `test`, DB tests on a local copy),
  a Vercel preview on the development project, then merge to `main` → Vercel deploys.
  A migration is tested on a restored copy first, then `pnpm db:push` on production by the
  Owner. Each fix closes its SUP-number with what was done.
- **Every week:** a 20-minute review (Owner, Accountant, maintainer): open requests,
  parallel-run days, anything slow or confusing for staff.

## 4. End of support (day 30)

- [ ] no blocking request open; normal ones planned
- [ ] parallel run signed (PARALLEL-RUN.md) and the old software stopped
- [ ] 30 nights of backups and a second restore drill
- [ ] daily health check green for the last 7 days
- [ ] Owner's sign-off: ____________________ Date: __________

## 5. Later: moving the app to the school's VPS

The database stays on Supabase; only the app moves.
1. Ubuntu LTS, Node 22, pnpm; `git clone`, the same environment variables as on Vercel
   in `/etc/schoolflow.env` (mode 600), `pnpm install --frozen-lockfile && pnpm build`.
2. Run `pnpm start` (port 3000) under **systemd** (restart always).
3. **Nginx** in front with HTTPS (certbot): `proxy_set_header Host $host;`
   `proxy_set_header X-Forwarded-Host $host;` and `proxy_set_header X-Forwarded-For
   $remote_addr;` (overwrite, never append: the login lockout and the audit trail use it),
   and set `TRUSTED_PROXY=nginx` in `/etc/schoolflow.env` (D-152: the app then believes only
   the last X-Forwarded-For entry). Port 3000 must not be reachable from outside
   (`ufw deny 3000`), or a client could skip Nginx and send its own header.
4. A systemd timer (or cron) calls the SMS worker every minute:
   `curl -fsS -X POST -H "X-Cron-Secret: …" https://<domain>/api/v1/sms/worker`; then
   disable the *SMS worker* workflow on GitHub. The same for the daily job (D-154): a timer
   once a day calls `curl -fsS -X POST -H "X-Cron-Secret: …" https://<domain>/api/v1/maintenance/daily`;
   then disable the *Daily maintenance* workflow.
5. Test on a temporary name (health, headers, sign-in with two-factor, a print), then switch
   the DNS; keep Vercel for a week, then remove it. `HEALTH_APP_URL` stays the same domain.
