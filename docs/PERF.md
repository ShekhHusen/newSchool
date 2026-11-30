# PERF — Measuring the signed-in screens

Owner's request 2026-11-29: the signed-in screens feel slow on the old office PC (Windows 7, Chrome 109) on a weak internet line. Speed is judged on `pnpm build` + `pnpm start`, never on `pnpm dev`. Always measure first, change, then measure again with the same steps.

## 1. The switch: `PERF_TIMING=1`

Off by default. Never set it on Vercel production.

```
pnpm build
PERF_TIMING=1 pnpm start          # Windows cmd: set PERF_TIMING=1 && pnpm start
```

With the switch on, every answer carries a `Server-Timing` header and the server window prints one line per request:

```
[perf] GET /people/students 200 head=38ms done=44ms calls=5 db.get_me=7 layout.get_me=8 ...
```

| Step name | What it is |
|---|---|
| `mw.claims`, `mw.get_me`, `mw.total` | the middleware: reading the session, `get_me()`, its whole time |
| `guard.get_me` | the route guard's `get_me()` in an API route |
| `layout.client`, `layout.get_me`, `layout.ensureYearsToday`, `layout.listYears`, `layout.calendar_status`, `layout.cookies` | each `await` of `src/app/(app)/layout.tsx` (they run one after another) |
| `db.<function>` / `db.table.<table>` | one call to Supabase (an RPC or a table read), function or table name only |
| `auth.<path>` | one call to Supabase Auth from the server |
| `total` | ms from the request reaching the Node server to its first byte (render included) |

The header has names and milliseconds only: no ids, filters, cookies, tokens or user data. Nothing goes from the middleware to the route (the header is on the answer only). With the switch off nothing is installed (`src/instrumentation.ts` → `src/lib/perf/register-node.ts`); tests: `src/lib/tests/perf-timing.test.ts`, `perf-hook.test.ts`, `perf-off.test.ts`.

## 2. `pnpm perf:report` (the server part)

With the app running as above, in a second window:

```
pnpm perf:report                                  # http://localhost:3000, 6 runs
set PERF_BASE_URL=http://localhost:3000 && pnpm perf:report
```

It signs in as the demo Accountant, Teacher and Manager (password `SEED_DEMO_PASSWORD` from `.env.local`; never printed), opens each of the ten screens six times (the first run warms up) and prints a table: TTFB, last byte, HTML size, middleware ms, layout ms, server total, how many `get_me` and database calls ran for the page itself. The API calls the page makes after it loads are not in it: read them in DevTools (§3).

## 3. In the browser (click by click, Chrome 109 on the office PC)

Data: the dev project after `pnpm db:reset` has the 2,000 fake students of `supabase/seed.sql`. For receipts, attendance, hostel, outpass and marks of today, run `scripts/perf/screens-data.sql` once in the Supabase SQL Editor of the **dev** project (fake data only; it refuses a database with another school).

1. `pnpm build`, then `PERF_TIMING=1 pnpm start`. Open Chrome at `http://localhost:3000` and sign in (Accountant for most screens, Teacher for attendance, marks and night roll call, Manager for outpass).
2. Press **F12** → **Network** tab. Tick **Disable cache**. Throttling dropdown: **No throttling** (first profile).
3. Open the screen's address (table below) in the address bar and press **Enter** (a full load).
4. Wait until the list shows. At the bottom of the Network tab read **requests**, **transferred** and **Finish**.
5. Click the first row (the page itself, type `document`) → **Timing** tab: **Waiting for server response** = TTFB; under **Server Timing** the steps of §1.
6. Filter **Fetch/XHR**: count the rows = API calls (click one → Timing → its Server Timing steps).
7. Filter **JS**: read the transferred kB at the bottom.
8. Second profile: Throttling dropdown → **Slow 3G**; then **Performance** tab → gear icon (Capture settings) → **CPU: 4x slowdown**; back to **Network** and repeat steps 3-7. (Chrome 109: the CPU setting is only in the Performance tab's gear.)
9. Also check one API row's **Response Headers**: `content-encoding: gzip` or `br` (on the local `pnpm start` the API answers are not compressed; Vercel compresses them).

### Template (owner fills in)

Date: ____ · PC: ____ · Line: ____ · Build: `git log -1 --oneline` = ____

| # | Screen | Address | Login | Profile | TTFB ms (doc) | Finish s | Requests | API calls (Fetch/XHR) | JS kB | Server total ms (doc) | get_me in the doc | Slowest API + ms |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | Dashboard | `/` | Accountant | No throttling | | | | | | | | |
| 1 | Dashboard | `/` | Accountant | Slow 3G + CPU 4x | | | | | | | | |
| 2 | Students list | `/people/students` | Accountant | No throttling | | | | | | | | |
| 2 | Students list | `/people/students` | Accountant | Slow 3G + CPU 4x | | | | | | | | |
| 3 | Fee collect + receipt register | `/money-in/fees` | Accountant | No throttling | | | | | | | | |
| 3 | Fee collect + receipt register | `/money-in/fees` | Accountant | Slow 3G + CPU 4x | | | | | | | | |
| 4 | Attendance | `/attendance` | Teacher | No throttling | | | | | | | | |
| 4 | Attendance | `/attendance` | Teacher | Slow 3G + CPU 4x | | | | | | | | |
| 5 | Marks entry | `/academics/marks` | Teacher | No throttling | | | | | | | | |
| 5 | Marks entry | `/academics/marks` | Teacher | Slow 3G + CPU 4x | | | | | | | | |
| 6 | Reports | `/reports` | Accountant | No throttling | | | | | | | | |
| 6 | Reports | `/reports` | Accountant | Slow 3G + CPU 4x | | | | | | | | |
| 7 | Day Book | `/reports/day-book` | Accountant | No throttling | | | | | | | | |
| 7 | Day Book | `/reports/day-book` | Accountant | Slow 3G + CPU 4x | | | | | | | | |
| 8 | Journal receipts list | `/money-in/journal-receipts` | Accountant | No throttling | | | | | | | | |
| 8 | Journal receipts list | `/money-in/journal-receipts` | Accountant | Slow 3G + CPU 4x | | | | | | | | |
| 9 | Outpass | `/boarding/outpass` | Manager | No throttling | | | | | | | | |
| 9 | Outpass | `/boarding/outpass` | Manager | Slow 3G + CPU 4x | | | | | | | | |
| 10 | Night roll call | `/boarding/hostel?tab=night` | Teacher | No throttling | | | | | | | | |
| 10 | Night roll call | `/boarding/hostel?tab=night` | Teacher | Slow 3G + CPU 4x | | | | | | | | |

Also note once: the Supabase project's JWT signing keys (Dashboard → Project Settings → JWT Keys). With the legacy shared secret every middleware run also calls Supabase Auth over the internet (`mw.claims` is then tens of ms or more); with the newer signing keys the session is checked on the server itself.

## 4. Local database (EXPLAIN)

A fresh local PostgreSQL with the 2,000 students: the local auth shim, every migration, `supabase/seed.sql`, `scripts/perf/local-demo-users.sql` (local only; refuses a Supabase project) and `scripts/perf/screens-data.sql`. The functions are run as the right signed-in user (`request.jwt.claims`, role `authenticated`) with `auto_explain` (`log_nested_statements`, `log_analyze`, `log_buffers`) for the plans and without it for the times.

## 5. Phase 1 baseline (2026-11-29, agent, local stack)

**Where measured:** this repository's cloud container: `pnpm build` + `PERF_TIMING=1 pnpm start`, real PostgREST 12.2.3 on a fresh local PostgreSQL 16.15 with the data of §4, a local stand-in for Supabase Auth (HS256 tokens), headless Chromium, cache off, 1366 px. App server, database and browser are on one machine, so there is **no internet delay** between them: these numbers show the work (how many calls, how much CPU), not the owner's line. Median of 3 runs.

### 5.1 Browser, no throttling

| Screen | Login | TTFB ms | Done ms | API calls | JS kB | get_me (page + its API calls) | DB calls | In-app: done ms | In-app: API | In-app: RSC requests | In-app: get_me |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Dashboard | accountant | 47 | 444 | 2 | 162 | 7 | 11 | 408 | 0 | 5 | 5 |
| Students list | accountant | 32 | 416 | 6 | 188 | 15 | 18 | 407 | 4 | 1 | 9 |
| Fee collect + receipt register | accountant | 30 | 361 | 4 | 176 | 10 | 12 | 407 | 2 | 1 | 5 |
| Attendance | teacher | 32 | 413 | 5 | 174 | 13 | 15 | 408 | 4 | 1 | 9 |
| Marks entry | teacher | 29 | 361 | 2 | 178 | 6 | 7 | 360 | 1 | 1 | 3 |
| Reports | accountant | 30 | 415 | 2 | 161 | 7 | 9 | 158 | 0 | 21 | 21 |
| Day Book | accountant | 29 | 405 | 3 | 172 | 9 | 11 | 410 | 1 | 1 | 3 |
| Journal receipts list | accountant | 32 | 311 | 4 | 175 | 10 | 13 | 358 | 2 | 1 | 5 |
| Outpass | manager | 26 | 358 | 4 | 177 | 11 | 13 | 408 | 2 | 1 | 5 |
| Night roll call | teacher | 29 | 360 | 5 | 188 | 13 | 14 | 408 | 4 | 1 | 9 |

"Done" = the last request of the page ended (no request for 0.6 s after it). "In-app" = from another page with `router.push` (what a menu click does). JS kB = transferred script bytes (uncompressed on the local server).

### 5.1b Browser, Slow 3G (400 kbit/s, 2 s round trip) + CPU 4x slowdown

One run per screen, "done" after 4 s without a request (with 0.6 s some slow pages were cut short, so that run was thrown away). The counts match §5.1.

| Screen | Login | TTFB ms | Done ms | API calls | JS kB | get_me | DB calls | In-app: done ms | In-app: API | In-app: RSC | In-app: get_me |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Dashboard | accountant | 2001 | 19811 | 2 | 162 | 7 | 10 | 4284 | 0 | 5 | 5 |
| Students list | accountant | 2000 | 22445 | 6 | 188 | 15 | 18 | 5002 | 4 | 1 | 9 |
| Fee collect + receipt register | accountant | 2000 | 19706 | 4 | 176 | 10 | 12 | 4902 | 2 | 1 | 5 |
| Attendance | teacher | 2001 | 19164 | 5 | 174 | 13 | 15 | 4710 | 4 | 1 | 9 |
| Marks entry | teacher | 2000 | 18851 | 2 | 178 | 6 | 7 | 4188 | 1 | 1 | 3 |
| Reports | accountant | 2000 | 26533 | 2 | 161 | 7 | 9 | 10412 | 0 | 21 | 21 |
| Day Book | accountant | 2000 | 18448 | 3 | 172 | 9 | 11 | 13024 | 1 | 1 | 3 |
| Journal receipts list | accountant | 2000 | 19637 | 4 | 175 | 10 | 13 | 4245 | 2 | 1 | 5 |
| Outpass | manager | 2000 | 19127 | 5 | 177 | 13 | 16 | 6639 | 3 | 1 | 7 |
| Night roll call | teacher | 2000 | 19683 | 5 | 188 | 13 | 14 | 5008 | 4 | 1 | 9 |

On this line the server's own work (tens of ms) hardly shows: what costs is the number of round trips one after another (2 s each), the bytes (about 170 kB of JavaScript ≈ 3.5 s at 400 kbit/s, the 439 KB Day Book answer ≈ 9 s, which is most of its 13 s in-app) and the 21 prefetch requests of Reports competing for the line (10.4 s in-app).

### 5.2 What runs how often (30 full loads above)

- `get_me`: **162 calls in 30 loads (5.4 per load)**. A page runs it 3 times (middleware, layout, the page's own `fetchMe`); every API call twice (middleware + route guard). Every link prefetch / RSC request runs the middleware's `get_me` too: the Reports page triggers **21** such requests on an in-app visit.
- On **every** signed-in page: `my_offline_pack` (30 of 30 loads, also for the Accountant who has nothing offline) and `year_end_reminder` (21 of 30: every office page). Each is an API call with 2 `get_me`.
- The layout's awaits run one after another: `get_me` → `ensure_years_today` → `fiscal_years` → `calendar_status` (about 15-25 ms locally; each one is one more round trip to Supabase on the real line). `ensure_years_today` runs on every full page render of an Owner or Accountant (42 of 66 layout renders in the server log), not on in-app clicks.

### 5.3 Database (2,000 students; times without auto_explain, median of 5, as the signed-in user)

| Function | Screen | ms | Finding (from the auto_explain plans) |
|---|---|---|---|
| `list_students` page 1 / page 40 | Students | 35.5 / 40.2 | **N+1 inside one query:** the planner guesses 1 row for the filtered students (2,000 in fact) and joins `classes` and `sections` in a nested loop, **2,000 loops each**; their RLS policies call `auth_school_id()` without `(select …)`, so it runs **4,014 times** per call. Then all 2,000 rows are sorted to keep 50. |
| `day_book` | Day Book | 25.0 | Not paged: the whole day in one answer. With 2,000 receipts in a day the answer is **439 KB** of JSON (11.7 ms only for building it); four layers of wrappers (`day_book_t6` → `t2` → `base`). Real days are smaller; noted, not urgent. |
| `attendance_sections` | Attendance | 10.3 | 104 `has_role()` and 63 `auth_school_id()` calls per run (per-row helper calls). |
| `my_offline_pack` | every page | 8.4 | Runs on every page load; marks read in a 154-loop nested loop. |
| `outpass_list` | Outpass | 7.6 | 67 `auth_school_id()` + 44 `has_role()` calls per run. |
| `list_payments` | Fee collect | 7.3 / 8.7 (page 40) | Seq scan of `payments` (2,000 rows), fine at this size. |
| `dashboard` | Dashboard | 7.2 | Seq scans of `payments`, `journal_lines`, `dues`; fine at this size. |
| `night_roll_sheet`, `night_absent_list` | Night roll call | 5.2, 4.9 | — |
| `student_attendance_sheet` | Attendance | 3.5 | — |
| `my_marks_assignments`, `night_roll_calls`, `list_hostels` | | 2.5, 2.3, 2.0 | — |
| `get_me`, `ensure_years_today`, `year_end_reminder`, `calendar_status`, `list_journal_receipts` | | 1.0, 0.8, 0.9, 0.7, 1.1 | Cheap each; the cost is how often they run (§5.2). |

Other: the local `pnpm start` sends API JSON **uncompressed** (`/api/v1/students` 22.9 KB, `/api/v1/day-book` 439 KB, with or without `Accept-Encoding: gzip`); pages are compressed. Vercel normally compresses at its edge: check `content-encoding` on the deployed app (§3 step 9). The switch's own cost: `/api/v1/me` 200 times, median 11.7 / 14.1 ms off (two runs) and 13.6 ms on, within the noise.

## 6. Phase 2 (2026-11-29, agent, same local stack as §5): before and after

Each item was built and measured on its own (`pnpm build` + `PERF_TIMING=1 pnpm start`, same data, same scripts). "Before" of an item = the build just before it. Local stack: no internet delay unless it says "+50 ms".

| # | Change | Measure | Before | After |
|---|---|---|---|---|
| 1 | Year-end reminder read by the layout (O/M/A), not an API call from every page | API calls on a cold load: Dashboard / Students / Fee collect / Reports / Day Book / Journal receipts | 2 / 6 / 4 / 2 / 3 / 4 | 1 / 5 / 3 / 1 / 2 / 3 |
| 1 | same | `get_me` per cold load, Dashboard | 7 | 5 |
| 1 | Empty offline pack (nothing to mark offline) of today < 15 min not fetched again | `/api/v1/me/offline-pack` on the 2nd load in the same browser: Accountant / Manager / Teacher (class teacher) | 1 / 1 / 1 (every load: 30 of 30 in §5) | 0 / 0 / 1 (a pack with sheets is refreshed as before) |
| 2 | `currentMe()`: one `get_me` per page render for the layout and the page | `get_me` in the page request (middleware + server) | 3 | 2 |
| 2 | same | `get_me` per cold load, Students / Attendance | 13 / 13 | 12 / 12 |
| 3 | Layout reads at the same time (`Promise.all`; the years list still after the years check) | Page TTFB with **+50 ms** per Supabase call (`pnpm perf:report`, median of 5): Accountant pages / Teacher pages / Manager outpass | 405-416 / 285-291 / 343 ms | 230-238 / 228-238 / 234 ms |
| 3 | same | Page server total (local, median of 30 loads) | 34.6 ms | 29.1 ms |
| 4 | `ensure_years_today` at most once a day per school while it has nothing to show | Runs in 30 page loads | 18 | 1 |
| 5 | `AppLink`: no prefetch on view (on pointer, focus or touch instead) | RSC requests on an in-app visit: Reports / Dashboard | 21 / 5 | 1 / 1 |
| 5 | same | Slow 3G + CPU 4x, in-app: Reports / Dashboard | 10,412 / 4,284 ms | 2,134 / 2,142 ms |
| 6 | Migration `20270117000000`: 13 read policies check the school once per statement | `list_students` page 1 / page 40 / search (DB, median of 5) | 35.5 / 40.2 / 6.9 ms | 12.2 / 15.6 / 5.3 ms |
| 6 | same | `auth_school_id()` calls in one `list_students` | 4,014 | 14 |
| 6 | same | `attendance_sections` / `outpass_list` | 10.3 / 7.6 ms | 9.3 / 7.1-7.4 ms (no change beyond noise) |

### 6.1 The whole phase per screen (Phase 1 baseline → after item 5; item 6 is in the database for both "after" runs)

| Screen | No throttle: cold done ms | Slow 3G + CPU 4x: cold done ms | Slow: in-app done ms | API calls (cold) | `get_me` (cold) |
|---|---|---|---|---|---|
| Dashboard | 444 → 279 | 19,811 → 11,626 | 4,284 → 2,142 | 2 → 1 | 7 → 4 |
| Students list | 416 → 323 | 22,445 → 15,043 | 5,002 → 4,947 | 6 → 5 | 15 → 12 |
| Fee collect + receipt register | 361 → 265 | 19,706 → 13,878 | 4,902 → 4,544 | 4 → 3 | 10 → 8 |
| Attendance | 413 → 258 | 19,164 → 15,388 | 4,710 → 4,693 | 5 → 5 | 13 → 12 |
| Marks entry | 361 → 263 | 18,851 → 13,667 | 4,188 → 4,204 | 2 → 2 | 6 → 6 |
| Reports | 415 → 212 | 26,533 → 12,177 | 10,412 → 2,134 | 2 → 1 | 7 → 4 |
| Day Book | 405 → 306 | 18,448 → 21,123 | 13,024 → 12,969 | 3 → 2 | 9 → 6 |
| Journal receipts list | 311 → 263 | 19,637 → 13,570 | 4,245 → 4,292 | 4 → 3 | 10 → 8 |
| Outpass | 358 → 259 | 19,127 → 15,190 | 6,639 → 6,654 | 4 → 4 | 11 → 10 |
| Night roll call | 360 → 313 | 19,683 → 16,342 | 5,008 → 4,995 | 5 → 5 | 13 → 12 |

Slow profile: one run per screen, so ± a second or two is noise (Day Book's cold 18.4 → 21.1 s is its 439 KB answer on a 400 kbit/s line, see 6.2). Teacher screens still fetch their offline pack on every load (by design) and their in-app clicks are unchanged: they are ruled by the API calls each page makes after it opens (Phase 4) and by the middleware + guard `get_me` on each of them (Phase 3).

### 6.2 Notes, no change in this phase (owner's decision 2026-11-29)

- **Day Book** (`day_book`, `GET /api/v1/day-book`): one answer for the whole day, not paged; with 2,000 receipts in a day it is 439 KB of JSON and 25 ms in the database, and on Slow 3G its download is most of the 13 s in-app. A normal day (tens of receipts) is small. Options for later: page the receipts list inside the Day Book (totals stay SQL aggregates), or send the receipt lines only when the section is opened.
- **Compression:** the local `pnpm start` sends API JSON uncompressed (with or without `Accept-Encoding: gzip`); pages are compressed. Vercel compresses at its edge; check `content-encoding: gzip` or `br` on an API answer of the deployed app (§3 step 9). If it is missing there, that is the next fix.

## 7. D-161 (Option A, 2026-11-29, agent, same local stack): one get_me per API request

| Measure | Before (build of 2f82f37) | After |
|---|---|---|
| `mw.get_me` / `db.get_me` in the 90-92 API answers of the 30 cold loads | 92 / 92 | **0 / 90** (one per answer) |
| `/api/v1/attendance/sections` with **+50 ms** per Supabase call (median of 20) | 237 ms | **178 ms** |
| `get_me` per cold load: Students / Attendance / Night roll call / Outpass | 12 / 12 / 12 / 10 | 7 / 7 / 7 / 5 |
| `get_me` per in-app click: Students / Attendance / Night roll call | 9 / 9 / 9 | 5 / 5 / 5 |
| Slow 3G + CPU 4x, cold / in-app, Attendance | 15,388 / 4,693 ms | 15,385 / 4,693 ms |

On the local stack Supabase answers at once, so the browser profiles barely move: the saving is one Supabase round trip per API request (the +50 ms row), which is what the line between the app server and Supabase costs on the real setup. Same status, message and cookies before and after for: forced password change, two-factor pending (Owner aal1), idle with the school's idle setting at 5 minutes, the default 60, a deactivated user, a role refusal, signed out, CSRF (DECISIONS D-161 "As built").
