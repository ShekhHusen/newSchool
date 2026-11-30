# API

Base path `/api/v1`. JSON over HTTPS. Auth: Supabase session cookie. Roles: **O** Owner, **M** Manager (Principal), **A** Accountant, **T** Teacher. `T*` = restricted scope (own class, own subjects, self). RLS in the database enforces the same rules; this table is the intended behaviour. Every endpoint here is backed by real tables and functions (D-030).

## 1. Conventions

**Success** `{ "data": {}, "meta": { "page": 1, "pageSize": 50, "total": 2000 } }` (`meta` on lists only).
**Error** `{ "error": { "code": "VALIDATION_ERROR", "message": "...", "details": [{ "path": "amount_paisa", "issue": "min 1" }] } }`

| HTTP | code | When |
|---|---|---|
| 401 | UNAUTHENTICATED | no or expired session |
| 403 | FORBIDDEN | role or scope not allowed |
| 404 | NOT_FOUND | missing or not visible to the caller |
| 409 | CONFLICT | duplicate, locked, closed day, item in use |
| 422 | VALIDATION_ERROR | bad input |
| 429 | RATE_LIMITED | too many requests |
| 500 | INTERNAL | unexpected; no internals exposed |

- Lists are always paged (D-047): `?page=1&pageSize=50&sort=name:asc&q=text` (max 100) returning `{ rows, total }`; large tables use `?cursor=&limit=50` returning `{ rows, nextCursor }`. Date-based lists and reports take `from` and `to` (the client sends the resolved preset; default Today, D-046). Async selects: `GET /lookup/:kind?q=` returns at most 20 rows.
- Money: integer paisa in `*_paisa`. Dates: `YYYY-MM-DD` (AD); responses may add read-only `*_bs` text with English month names.
- `Idempotency-Key: <uuid>` is required on every POST that moves money (receipts, vouchers, sales, purchases, advances, salary payments, day closing).
- **Delete rules:** `DELETE` is allowed only for records never used elsewhere; otherwise `409` with `{ "canArchive": true }`. Posted money records are never deleted; use reverse or adjust.
- **Year and back-dating:** the year always comes from the entry date; there is no year parameter on login. Every posting endpoint accepts `entryDate` (default today) and a `reason` that is required when the date is before today. `409 DAY_CLOSED` for a cash or bank effect on a closed day; `409 CLOSED_PERIOD` with `canPostAsPriorYear: true` when the date falls in a closed fiscal year (the client may then repeat the call with `postAsPriorYear: true`). `POST /purchases` takes `billDate`.
- `GET /me` returns `currentFiscalYear`, `currentAcademicYear` and their status. `GET /fiscal-years` lists years for the **View year** selector.
- **Offline sync (T2.2b, D-101):** `PUT /attendance/students` and `PUT /attendance/employees` accept `batchId` (uuid) and per-row `clientMarkedAt` (ISO time of Save on the device); `PUT /exams/:id/marks` follows in Phase 3. The response is `{ applied, skipped, conflicts[], duplicate }` (`saved` and `changed` stay for older callers). The server dedupes by `batchId`: a repeated batch returns the first answer with `duplicate: true` and changes nothing; the same id from another user or for another section/day is `409`. A row is applied only when its `clientMarkedAt` is newer than the stored `marked_at` (or the stored mark is the caller's own); otherwise it is skipped and returned in `conflicts[]` as `{ id, type_id, remark, marked_at, marked_by_name }` ("Owner already changed this"); the same value is counted in `skipped`. Rows without `clientMarkedAt` are applied as before. **Two devices (D-148):** `PUT /attendance/students`, `PUT /hostel-night` and `PUT /marks/sheet` also accept an optional `deviceId` (uuid, made once per browser profile; a body without it is judged by the old rule). A queued row of the **same user** from **another device** is not applied when the stored row's device time is newer; it comes back in `conflicts[]` with `reason: "other_device"` and `client_marked_at` (that device's time; Pending Sync shows "Your other device saved a newer mark (09:05)"). Other conflicts carry `reason: "other_user"`. An **online Save sends no `clientMarkedAt`**: it always applies and the row keeps the server time. The same values again are skipped; when the same user saves them later, only the stored time / device move on. Role and scope are checked on arrival: a teacher who lost the class gets `403`, a locked day (edit window passed) `409`, and the batch is not kept. Money endpoints are never queued (D-024).
- Every mutation writes an audit entry. Validation is Zod on the server.

## 2. Endpoints

### Auth, users, settings, audit
| Method | Path | Roles | Purpose |
|---|---|---|---|
| POST | /auth/login | public | `{identifier, password}`; identifier is a username or an email; `401` one message for every wrong input, `429` while this account is locked from this IP (D-073, D-153) or inside the soft wait ("Wait N seconds and try again."); returns `{ mustChangePassword }` |
| POST | /auth/logout | any | end session |
| POST | /auth/change-password | any | required on first login and after a reset (`mustChangePassword`) |
| POST | /auth/forgot-password | public | emails a reset link only to users with a real email; same reply for every input; rate limited |
| POST | /auth/heartbeat | any | keeps the idle clock moving while the user types (D-075) |
| GET | /auth/confirm | public | landing of the reset-password email (`?code=` or `?token_hash=&type=recovery`); sets the forced change and opens /change-password |
| GET | /auth/two-factor | any | `{ state: "ok" \| "enroll" \| "verify" }` for this session (T7.4, D-142) |
| POST | /auth/two-factor/enroll | O (others optional) | new authenticator: `{ factorId, qrCode, secret }` (old unfinished setups removed); `409` when one is already set up |
| POST | /auth/two-factor/verify | O (others with an authenticator) | `{ code, factorId? }` → session at aal2; `422` wrong code; `429` after 5 wrong codes in 15 minutes (locks the login too) |
| GET | /me | any | profile, roles, own classes, current years, `mustChangePassword`, `twoFactor` (T7.4) |
| GET | /me/offline-pack | everyone | `{ user_id, today, generated_at, types[], sections[{ section_id, class_id, class_name, section_name, students[{ id, roll_no, full_name }] }] }`: only the sections the user is class teacher of today (max 20 × 300), student attendance types; no money or salary data (T2.2b) |
| GET, POST, PATCH | /users | O | users and roles (`GET ?page&pageSize&q&status` → `{ rows, total, activeOwners }`, each row with `lockedUntil` and `lockPlaces[{ place, lockedUntil }]` (IP start only, D-153); `POST` answers `{ userId, temporaryPassword }` once; `PATCH /users/:id` name, email, phone, roles); `POST /users/:id/reset-password` returns a one-time temporary password; `POST /users/:id/unlock` (every place at once); `POST /users/:id/deactivate`, `/reactivate`; `POST /users/:id/reset-mfa` (any account but one's own; an Owner enrols again at the next sign-in, D-077, D-142) |
| GET, PATCH | /school | GET all; PATCH O | profile (visible fields only; hidden fields refused, D-045); `POST /school/images` `{ kind, contentType, size }` (O) returns a one-time signed upload URL |
| GET, PUT | /settings | GET O,M; PUT O | typed settings (defaults per PRD §6.4); effective-dated |
| GET, POST, PATCH | /number-series | O,A | design a series (type, prefix, suffix, lengths, start/end, valid dates); next number upward only, `409 NUMBER_TOO_LOW`; `409 SERIES_EXHAUSTED` or `SERIES_NOT_VALID` when issuing; audited (D-048) |
| GET, PUT | /form-config/:screen | GET all; PUT per D-045 | fields with core/optional, enabled, required; audited |
| POST | /attachments/upload-url, GET /attachments/:id/url | by record permission | signed upload and download URLs; 2 MB, 3 files per record |
| GET, PATCH | /academic-years, /fiscal-years | GET all; PATCH O | Baisakh–Chaitra, created automatically (D-078); `PATCH /:id { label }` edits the label |
| GET | /modules | all | menu registry with status (`active`/`coming_soon`) for the caller |
| GET | /audit-logs | O | `?from&to&user&action&table&q&cursor&limit`, newest first, keyset (D-047), `{ rows, total, nextCursor }`; `GET /audit-logs/options` lists actions and tables; `GET /users/lookup?q=` for the user filter |

### Lookups and academic structure
| Method | Path | Roles | Purpose |
|---|---|---|---|
| GET | /lookups/provinces, /lookups/districts?parent=, /lookups/municipalities?parent= | all staff | address pick lists `{ rows: [{ value, label }] }` (T1.6) |
| GET, POST, PATCH, DELETE | /classes, /subjects (+ `/:id/archive`), /sections (POST, PATCH, DELETE, archive) | GET all; write O,M | lists paged with `q` and `archived`; DELETE only when unused, else `409` (archive); `GET /classes/:id/detail` sections, class teachers and subjects; `GET /subjects/lookup?q=` |
| POST, PATCH, DELETE | /class-subjects | O,M | class, subject, teacher and optional fields (D-049) |
| PUT | /class-teachers | O,M | `{ sectionId, teacherEmployeeId \| null }` for the current academic year; `GET /employees/lookup?q=` for teacher pick lists |
| GET, PUT | /class-routines | GET all (T own); write O,M | |

### People
| Method | Path | Roles | Purpose |
|---|---|---|---|
| GET, POST | /employees | GET O,M,A; POST O,M | `?page&pageSize&q&status&type`; fields per Configure (D-045); `GET /employees/next-code`; `POST /employees/photo-upload` signed URL |
| GET, PATCH, DELETE | /employees/:id | GET O,M,A, T self; PATCH, DELETE O,M | DELETE only when unused, else `409` (deactivate) |
| POST | /employees/:id/deactivate, /reactivate | O,M | `{ reason, date }` (reason required to deactivate) |
| PUT | /employees/:id/login | O | `{ userId \| null }` link or unlink a login (one per employee) |
| GET, POST | /students | GET O,M,A, T*; POST O,M | `?page&pageSize&q&classId&sectionId&status`; full admission form with `guardians[]` (T1.8) |
| GET, PATCH | /students/:id | O,M,A; T*; PATCH O,M | student number cannot change; restricted fields only for O,M (D-082); includes guardians, history, siblings |
| POST | /students/:id/deactivate, /students/:id/readmit | O,M | `{ reason: left\|tc_issued\|passed_out, date, tcNo?, note? }`; re-admission `{ date, classId, sectionId, rollNo, reason }` keeps the number |
| GET, POST, DELETE | /students/:id/siblings | GET O,M,A; POST, DELETE O,M | GET suggestions (same parent name and phone); POST `{ siblingId }` links into one family; DELETE unlinks |
| GET | /students/lookup?q=&all=1, /students/next-number, /classes/options | O,M,A (options: all) | async student search (max 20); suggested number; classes with sections for pick lists |
| GET, POST, PATCH, DELETE | /founders, /founders/:id, /founders/:id/archive, /founders/lookup | GET O,A (not M, D-127); write O | Configure screen `founders` (name, phone core; address, email, share % optional); a used founder is archived (DELETE → 409 `IN_USE`); list has capital in, withdrawn, balance (T4.1, D-122) |
| GET | /founders/:id/statement?from&to&page[&format=csv] | O,A | founder capital and drawings lines, opening / running / closing; CSV reads every page; A4 print at /reports/founder-statement/print |
| POST | /imports/students, /imports/employees, /imports/opening-balances, /imports/marks | O,M (opening balances O,A) | `{ csv, mapping, dateFormat: bs\|ad, dryRun }` (T1.9, D-083); report `{ total, valid, skipped[], errors[] }`; `GET /imports/:kind/template` (CSV, or `?format=json` columns). Students: no roll column (a Roll / Roll no. column is a row-1 error; rolls come from Academics > Roll Numbers, D-149); sample `docs/samples/students-import-sample.csv` |

### Fees and accounts
| Method | Path | Roles | Purpose |
|---|---|---|---|
| GET, POST, PATCH | /fee-heads, /fee-structures, /income-expense-heads, /fee-plan-lines, /concessions | GET O,M,A; write O,A | paged (`?academicYearId&classId&studentId&kind`); amounts in rupees in the body (`amount`, `percent`), paisa / basis points in the DB; DELETE for class fee lines, plan lines and concessions (soft); `GET /fee-heads/options` (D-085) |
| GET | /students/:id/fee-plan?month= | O,M,A | effective plan for a BS month (class default, own line, concessions); own lines and concessions are edited through /fee-plan-lines and /concessions |
| GET, POST, PATCH | /concessions | GET O,M,A; write O,A | discount, scholarship, sibling, staff-child |
| POST | /dues/generate | O,A | `{bsYear, bsMonth, classIds[], dueDate, excludeStudentIds[], remarks}`; confirmation on client |
| POST | /fee-bills/generate | O,A | `{ bsYear, bsMonth, classIds }` one bill per student (idempotent, posts nothing); print all at the page `/generation/dues/bills?year&month&chunk` (200 per part, D-052, D-087) |
| GET | /students/:id/dues, /students/:id/ledger?from&to | O,M,A | open dues with due and advance; student ledger with opening, running and closing balance |
| POST | /payments | O,A | **student receipt** (Idempotency-Key) |
| GET | /payments, /payments/:id/receipt | O,M,A | list; print data |
| POST | /journal-receipts | O,A | receipt from a non-student |
| GET | /journal-receipts | O,M,A | |
| page | /money-in/fees/receipt/:id, /money-in/journal-receipts/receipt/:id | O,M,A | A4 print; each opening is logged in `receipt_print_log` (insert-only) and audited (`print` / `reprint`); the first is the original, later ones carry "DUPLICATE · printed again (n) · date" on every copy (D-147) |
| POST | /vouchers | O,A | payment or expense record |
| GET, POST, PATCH | /bank-accounts | GET O,M,A; write O,A | each bank gets its own ledger account (D-085) |
| GET, POST, PATCH | /number-series | GET O,M,A; write O,A | design, next number, last used; raise only (D-048, D-084) |
| GET, POST | /opening-balances | GET O,M,A; POST O,A | |
| GET | /day-book | O,M,A | `?date` with sections and balances (PRD §8) |
| GET | /trial-balance?asOf, /bank-accounts/options?kind | O,M,A | trial balance; banks and heads for pick lists |
| POST | /opening-balances/students | O,A | posts every opening typed on admission forms |
| POST | /day-closings | O,A | cash and per-bank counted; locks the day |
| POST | /day-closings/:date/reopen | O | |
| POST | /entries/:id/reverse | O,A | reason required; optional owner approval; `409 CLOSED_PERIOD` if the entry is in a closed fiscal year |
| POST | /entries/:id/adjust | O,A | linked adjusting entry; reason required; for an entry in a closed year it is dated in the open year and stores `priorYearRef` |
| GET | /accounts, /journal-entries | O,M,A | chart, ledger |
| GET | /collection-reminders | O,M,A | `?classId&sectionId&routeId&minRupees&monthsOverdue&q&page`; students who owe as of today (due = Student Receivable balance), server-paged, totals over the whole filter; each row has its own WhatsApp text and the last reminder (T4.3, D-124) |
| POST | /collection-reminders/log | O,M,A | `{ studentId, channel: whatsapp\|copy }`; records who, when, student and the amount the database reads now; answers the text and the wa.me link (opened by the browser on click) |
| GET | /collection-reminders/log | O,M,A | `?from&to&q&page`; reminder log, newest first, totals over the range |
| GET, PUT | /collection-reminders/template | read O,M,A; save O,A | `{ template }` with {school} {student} {amount} {due_date} {contact}; empty = default; audited |

### Suppliers, inventory, sales
| Method | Path | Roles | Notes |
|---|---|---|---|
| GET/POST | /suppliers | GET O,M,A; POST O,A | paged with ledger balance; Configure screen `suppliers` |
| PATCH/DELETE | /suppliers/:id | O,A | DELETE only when never used, else 409 `IN_USE` |
| POST | /suppliers/:id/archive | O,A | `{ active }` |
| GET | /suppliers/lookup, /suppliers/:id/open-items, /suppliers/:id/ledger | O,M,A | async search; unpaid purchases and on-account payments; supplier ledger |
| GET/POST | /purchases | GET O,M,A; POST O,A | `Idempotency-Key`; bill date = posting date; lines with `headId` or `variantId`; discount, VAT (setting) |
| GET | /purchases/:id | O,M,A | lines and allocated payments |
| GET/POST | /supplier-payments | GET O,M,A; POST O,A | `Idempotency-Key`; `allocations` against purchases, rest on account; TDS (setting) |
| POST | /supplier-payments/:id/allocate | O,A | allocate the on-account part later |
| POST | /attachments/upload-url, GET/POST /attachments, DELETE /attachments/:id | O,A (GET O,M,A) | D-051: purchases and vouchers, PNG/JPG/PDF ≤ 2 MB, 3 per record, 5-minute signed links |
| GET/POST | /items | GET O,M,A; POST O,A | Configure screen `items`; no sizes = one "Standard" size |
| PATCH/DELETE | /items/:id; POST /items/:id/archive | O,A | delete only when unused (`IN_USE`) |
| GET/POST | /items/:id/variants | GET O,M,A; POST O,A | sizes |
| PATCH/DELETE | /item-variants/:id; POST /item-variants/:id/archive | O,A | |
| GET | /item-variants/lookup | O,M,A | async search with stock and prices |
| GET | /stock, /stock/:variantId/ledger | O,M,A | stock as of today (value = Inventory); stock ledger |
| POST | /stock/openings, /stock/adjustments | O,A | `Idempotency-Key`; adjustment needs a reason; never below zero (409 `NEGATIVE_STOCK`) |
| GET/POST | /sales | GET O,M,A; POST O,A | `Idempotency-Key`; `on_account` (students only) adds a due |
| GET, POST, PATCH, DELETE | /transport-routes, /transport-routes/:id, /transport-routes/:id/archive, /transport-routes/:id/stops, /route-stops/:id, /route-stops/:id/archive | GET O,M,A; write O,M | Configure screens `transport_routes` (name; vehicle, driver, phone, seats) and `route_stops` (name, monthly fee in Rs.; ward, municipality, order); used ones archived (DELETE → 409 `IN_USE`); list has stops, students and seats flags (D-050, D-123) |
| GET | /transport/options, /transport-routes/:id/students?stopId&page | O,M,A | pick list (active routes with stops, fees, seats); route list by stop (paged), A4 print at /setup/transport/print?route= |
| GET, POST | /students/:id/transport, /students/:id/transport/end | GET O,M,A; POST O,M,A | `{ stopId, startBsYear, startBsMonth }` writes the Transport fee plan line from that month (next dues run); answer `{ fee_paisa, route_students, capacity, over_capacity, start_bs_year, start_bs_month, start_moved }` (warning only; a changed stop starts on the first unbilled month when asked later, D-127); end `{ endBsYear, endBsMonth }` = last month billed. The admission / edit body may carry `transport` (object, or `null` to end with this month) |
| GET, POST, PATCH, DELETE | /hostels, /hostels/:id, /hostels/:id/archive, /hostels/:id/rooms, /hostel-rooms/:id, /hostel-rooms/:id/archive, /hostel-rooms/:id/beds, /hostel-beds/:id, /hostel-beds/:id/archive | GET O,M,A + warden (own hostel); write O,M | Configure screens `hostels` (name, type boys / girls / mixed, monthly fee in Rs.; note) and `hostel_rooms` (number, floor, capacity; room type, fee override); a new room gets one bed per place; used ones archived (DELETE → 409 `IN_USE`); a warden gets no fee (D-133) |
| POST, DELETE | /hostels/:id/wardens, /hostel-wardens/:id | O,M | `{ employeeId }` or `{ userId }`; answer `{ id, has_login }`; no new app role (D-133) |
| GET | /hostel-occupancy?hostelId&floor&vacant&q&page | O,M,A + warden (own hostel; Teacher 403) | one row per bed, paged, `{ total, occupied, vacant, rows }`; `options=1` = vacant beds as async-select options; A4 print at /boarding/hostel/print (same filters) |
| GET, POST | /students/:id/hostel, /students/:id/hostel/vacate | GET O,M,A + warden; POST O,M | `{ bedId, startDate, feeBsYear, feeBsMonth, confirmGender? }` allocates or moves; 409 `BED_TAKEN`, 409 `GENDER_MISMATCH` until confirmed; answer `{ fee_paisa, fee_from_bs_year, fee_from_bs_month, fee_moved, room_students, capacity, over_capacity, gender_warning }`; vacate `{ endDate }` (D-133) |
| GET, PUT | /hostel-night?hostelId&date | O,M any hostel; warden own (last 7 nights); A, T 403 | the night roll call sheet (allocated students, room, bed, class, mark, holiday shown but not a block); PUT `{ batchId?, hostelId, date, rows: [{ studentId, status present / absent / on_leave / sick, remark?, clientMarkedAt? }] }` → `{ applied, skipped, conflicts }`; with batchId deduped (offline queue, D-022) (D-134). A warden's night older than 7 days is 422 "This night is older than 7 days. Ask the Manager to mark it." (shown on Pending Sync, D-147) |
| GET | /hostel-night/calls?date&missing=1, /hostel-night/absent?date&page | O,M all; warden own | roll calls of a night per hostel (students, marked, missing, counts — every count over that night's roster only, D-147; missing first); absent and sick students, paged (D-134) |
| GET, POST, PATCH, DELETE | /mess-plans, /mess-plans/:id, /mess-plans/:id/archive, /mess-students?planId&q&page | GET O,M,A; write O,M | Configure screen `mess_plans` (name, monthly fee in Rs.; note); used plans archived (DELETE → 409 `IN_USE`); students on plans paged with the fee total (D-135) |
| GET, POST | /students/:id/mess, /students/:id/mess/stop | GET O,M,A; POST O,M | `{ planId, startBsYear, startBsMonth }` writes the Mess Fee plan line (a later change starts at the first unbilled month: `start_moved`); stop `{ endBsYear, endBsMonth }`, never before the last billed month (D-135) |
| GET, PUT | /mess-menu | GET O,M,A + wardens; PUT O,M | weekly menu `{ rows: [{ weekday 0-6 Sunday first, meal breakfast / lunch / snacks / dinner, items }] }`, empty items remove a meal; A4 print at /boarding/mess-laundry/menu-print (D-135) |
| GET, POST | /laundry?from&to&hostelId&status&q&page, /laundry/:id | O,M any hostel; warden own; A, T 403 | log opens on Today (presets); add `{ hostelId, studentId, givenOn, items, note?, requestId? }` (the same requestId again returns the first entry, D-147); close `{ action: "return", returnedOn, count, issue? }` (fewer back needs a note) or `{ action: "cancel", reason }`; A4 print at /boarding/mess-laundry/laundry-print (D-135) |
| GET | /hostel-students?hostelId&q | O,M any hostel; warden own; A, T 403 | today's students of the hostel (max 20) for the laundry, outpass and visit pickers; was `/laundry/students` (renamed in D-147) |
| GET, POST | /outpasses?from&to&hostelId&status&q&page, /outpasses/:id | O,M all hostels; warden own; A, T 403 | request `{ hostelId, studentId, outDate, returnDate, reason, pickupBy?, pickupPhone?, confirmPickup? }` (409 `OPEN_OUTPASS`; a pick-up person who is not a saved guardian by name or phone is 409 `UNSAVED_PICKUP` until sent with `confirmPickup`, then marked `pickup_unregistered`, D-147); step `{ step: approve / reject (O, M only) / out / returned / cancel, note? }` (reject and cancel need a reason; 409 `STEP_NOT_ALLOWED` out of order or when an approved one has passed its return date); list = leaving date in the range plus every open one plus the ones that expired the day after their return date in the range; GET first marks approved outpasses never used by their return date `expired` (audited, D-147); `status=overdue` for Out past the return date, `status=expired`; rows carry `return_note` ("Student left the hostel"); GET :id = the gate slip; A4 at /boarding/outpass/slip?id= and /boarding/outpass/list-print (D-136) |
| GET, POST | /guardian-visits?from&to&hostelId&q&page, /guardian-visits/:id/close | O,M all; warden own; A, T 403 | `{ hostelId, studentId, visitorName, relation?, phone?, purpose?, timeIn?, confirmUnregistered?, requestId? }` (the same requestId again returns the first visit with `duplicate: true`, D-147); a visitor not saved as the student's guardian (phone or name) is 409 `UNREGISTERED_VISITOR` until confirmed; close `{ timeOut? }` (D-136) |
| GET, POST, PATCH | /health-visits?from&to&outcome&voided&q&page, /health-visits/:id, /health-visits/:id/void, /students/:id/health, /health/students?q | O, M, named health staff; everyone else 403 | sick-room visits `{ studentId, visitAt?, complaint, temperatureC?, treatment?, outcome back_to_class / rest / sent_home / hospital, followUp?, restUntil?, requestId? }` (restUntil only with rest, the visit day to 14 days after; the night roll call pre-fills Sick on each of those nights; the same requestId again returns the first visit, D-147); void `{ reason }` (never deleted); student health = restricted fields + visits; **every read is logged** (D-137) |
| GET, POST, DELETE | /health-staff, /health-staff/:id | O | `{ userId }` names a user as health room staff; removal ends access at once (D-137) |
| POST | /founders/:id/entries | O | `Idempotency-Key`; `{ date, reason?, kind: capital_in\|withdrawal, amount_paisa, method, bankAccountId?, reference?, narration? }`; FE-{FY} number; withdrawal above the founder balance or the cash/bank balance → 409 `OVERDRAWN` (D-122); reverse with /entries/:id/reverse (Owner only for founder entries, D-127) |
| GET | /founder-entries?from&to&q&founderId&page | O,A | register; `total_paisa` = capital in − withdrawals (posted) |

### Corrections, imports, reconciliation (T1.11, T1.16, T1.21)
| Method | Path | Roles | Notes |
|---|---|---|---|
| GET | /entries | O,M,A | posted entries by document no., #entry no. or narration |
| POST | /entries/:id/reverse | O,A | with Owner approval on (D-027): 202 `{ pending, requestId }` for the Accountant |
| POST | /entries/:id/adjust | O,A | `Idempotency-Key`; `{ kind: "student", studentId, direction, amount_paisa, date?, reason }` or `{ kind: "ledger", debitAccountId, creditAccountId, … }`; 202 when it waits for the Owner |
| GET | /adjustments, /correction-requests | O,M,A | registers |
| POST | /correction-requests/:id/decide | O | `{ approve, note }` |
| GET | /accounts/adjustable | O,M,A | accounts a ledger adjustment may use |
| POST | /imports/openings | O,A | `{ csv, dateFormat, dryRun }`; dry run rolled back; all or nothing; posted parties skipped |
| GET | /imports/openings/template | O,A | CSV template |
| GET | /reconciliation | O,M,A | trial balance, Student Receivable = dues, Supplier Payable, Inventory = stock, Salary Payable |
| GET | /dashboard (page `/`, function `dashboard`) | all | O/M/A money widgets; Teacher own classes only |

### Attendance and leave
| Method | Path | Roles | Purpose |
|---|---|---|---|
| GET, POST, PATCH | /attendance-types[/:id] | GET all (`?for=student|employee`); write O,A | configurable, pay factor; system types guarded (T2.1) |
| GET | /attendance/sections | all (T: classes taught) | section picker (T2.2) |
| GET, PUT | /attendance/students | GET O,M,A, T* who teaches; PUT O,M any past day, T class teacher in the edit window | `?sectionId&date`; PUT sends changed rows only (max 300) with `batchId` and `clientMarkedAt` per row; answers `{ applied, skipped, conflicts[] }` (§1 Offline sync, T2.2b) |
| GET, PUT | /attendance/employees | O,M,A; T gets 403 | `?date&q&page`; PUT changed rows (max 100) with `batchId` and `clientMarkedAt`; same answer and conflict rule as students (T2.4, T2.2b) |
| POST | /attendance/employees/fill | O,M,A | every unmarked active employee: Present, or Holiday on a day off |
| GET | /me/attendance | all | own employee only, `?from&to&page` (T2.5) |
| GET | /attendance/register | O,M,A; T* own sections; staff O,M,A | `?kind&sectionId&from&to&page[&format=csv]`, max 32 days (T2.3) |
| GET | /attendance/reports/summary, /attendance/reports/classes | O,M,A; T* own sections | `?from&to&page[&format=csv]`; totals are SQL aggregates |
| GET, POST | /leave | GET what the caller may see (pending ignores dates); POST all (student: office or class teacher; employee: self or office) | T2.6 |
| POST | /leave/:id/decide | O,M | `{approve, note}`; approval marks the days as the leave type (days off skipped) |
| GET | /leave/students, /leave/employees | students: all (T own class); employees: O,M,A | pickers, max 20 |
| GET, POST, PATCH, DELETE | /calendar-events[/:id], POST /calendar-events/:id/archive, POST /calendar-events/:id/confirm | GET all (`?from&to&q&type&view&page&pageSize`; A and T see All/Staff active only, `view=drafts|archived` O,M); write O,M | events calendar (T2.4, T5.1, D-128); DELETE refuses a used holiday 409 `IN_USE` (archive it); a holiday change in a closed year or a verified salary month 409 `CLOSED_PERIOD` |

### Salary (T2.7-T2.11, built)
| Method | Path | Roles | Purpose |
|---|---|---|---|
| GET, POST | /salary/structures | GET O,M,A; POST O,A | list: active staff with the structure in force this month (paged, `q`); POST `{ employeeId, effectiveFrom (1st of a BS month), basic_paisa, components[{ name, kind, amount_paisa or percent_bp }], ssf, pf, monthly_tax_paisa, note }`; an increment is a later month; 409 IN_USE when the month or row is used by a verified run |
| GET | /salary/structures/:employeeId | O,M,A | every structure row, newest first |
| GET | /salary/employees?q= | O,M,A | active employees for pick lists (max 20) |
| GET, POST | /salary/advances | GET O,M,A; POST O,A + Idempotency-Key | `?employee&open=1&q&page`; POST `{ employeeId, date, reason?, amount_paisa, monthly_paisa, startYear?, startMonth?, method, bankAccountId?, reference, note }` → `{ id, advance_no }` (ADV series); Dr Employee Advances / Cr Cash or Bank |
| POST | /salary/advances/:id/pause, /salary/advance-pauses/:id/cancel | O,A | pause one BS month of recovery `{ bsYear, bsMonth, reason }`; withdraw a pause |
| GET, POST | /salary/adjustments | GET O,M,A; POST O,A | `?year&month&page`; POST `{ employeeId, bsYear, bsMonth, kind: earning or deduction, amount_paisa, reason }` (bonus, overtime, one-off deduction) |
| POST | /salary/adjustments/:id/cancel | O,A | `{ reason }`; only while the month is not verified |
| GET, POST | /salary/runs | GET O,M,A; POST O,A | list runs; POST `{ bsYear, bsMonth, treatUnmarkedPresent }` calculates or recalculates the draft with the engine → `{ runId, slips, unmarkedDays, withoutStructure[] }` |
| GET | /salary/runs/month?year&month&q&page | O,M,A | the month's run (status, `stale`), totals, a page of slips |
| POST | /salary/runs/:id/remark | O,A | `{ employeeId, remark }` on a draft (optional field) |
| POST | /salary/runs/:id/verify | O,A | posts the journal dated the last day of the month (200) or, with Owner approval on, waits for the Owner (202 `{ status: awaiting_approval }`); 409 STALE, UNMARKED, NEGATIVE_NET, IN_USE |
| POST | /salary/runs/:id/decide | Owner | `{ approve, note }`; reject needs a note and returns the run to draft |
| POST | /salary/runs/:id/pay-all | O,A + Idempotency-Key | `{ date, reason?, method, bankAccountId?, reference }` → `{ payments, total_paisa }`; one SY payment per employee |
| GET | /salary/slips/:id | everyone | payslip; office any slip, an employee only their own verified slip, else 404 |
| POST | /salary/slips/:id/pay | O,A + Idempotency-Key | `{ date, reason?, amount_paisa, method, bankAccountId?, reference }` → `{ id, payment_no }`; full or part; Dr Salary Payable / Cr Cash or Bank |
| GET | /salary/payments?from&to&q&page | O,M,A | salary payment register |
| GET | /employees/:id/ledger?from&to&page | O,A (D-127) | employee ledger (Employee Advances and Salary Payable lines) |
| GET | /me/salary?page, /me/ledger?from&to&page | everyone | own payslips, advances, balances and ledger only |

Reversal of a salary run, a salary payment or an advance goes through Reverse and Adjust (`/entries/:id/reverse`): a run with posted payments, or an advance already recovered, is refused (409).

### Academics and results
| Method | Path | Roles | Purpose |
|---|---|---|---|
| GET, POST, PATCH | /grade-scales | GET all; write O,M | grades, GPA, pass rule |
| GET, PUT | /classes/:id/subject-marks | GET O,M,T*; PUT O,M | theory/practical/internal full and pass marks |
| GET, POST, PATCH | /exams | GET O,M,T*; write O,M | terminals 1–4, class tests |
| PUT | /exams/:id/roll-numbers | O,M | |
| GET, PUT | /exams/:id/marks | O,M; T* own subjects | `?subjectId`; lock rules |
| POST | /exams/:id/marks/submit, /unlock | submit T*,O,M; unlock O,M | |
| POST | /exams/:id/verify, /publish | O,M | principal verification |
| GET | /exams/:id/results, /results/yearly | O,M | terminal-wise and yearly |
| GET | /students/:id/report-card, /marksheet | O,M | `?examId` or `?yearly=true` |
| GET, POST | /certificates | O,M | marksheet, character, TC; sequential numbers; register |
| GET | /certificates/:id/print | O,M | A4 data |

### Year-end
| Method | Path | Roles | Purpose |
|---|---|---|---|
| POST | /year-end/preview | O,M | promotion list with overrides |
| POST | /year-end/promotions | O,M | run promotions (confirm; snapshot first) |
| POST | /year-end/fiscal-close | O,A | carry forward dues, close year, open new year |
| GET | /year-end/readiness | O,M,A | `daysLeft`, `yearEnded` and role-relevant items (key, label, severity, status, count, link); drives the banner and popup |
| POST | /year-end/reminders/snooze | O,M,A | hide today's popup until tomorrow (per user) |
| POST | /year-end/new-year-setup/preview | O,M,A | what would be copied, with counts |
| POST | /year-end/new-year-setup | O,M,A | copy chosen sections (fees O,A; academic O,M); idempotent; returns a report |

### Reports
| Method | Path | Roles | Purpose |
|---|---|---|---|
| GET | /reports/:name | O,A; M view | `?from&to&format=json|csv|xlsx`. Names: student-ledger, employee-ledger, day-book, outstanding, monthly-report, class-attendance, attendance, receipt-register, payment-register, sales-register, purchase-register, trial-balance, income-expense, stock-ledger, salary-sheet, exam-results |
| GET | /reports/:name (built, T4.4a/b) | money reports O,M,A (employee-ledger O,A); class-attendance and attendance also T (own classes) | `?from&to&page&pageSize` + the report's filters (`q`, `classId`, `sectionId`, `routeId`, `studentId`, `employeeId`, `variantId`, `accountType`, `method`, `kind`, `section`, `minRupees`); `{ total, totals, rows, meta, csvParts }`, totals over the whole filter. `&format=csv&part=N`: server-built CSV, 1,000 rows per part, `Link: rel="next"` and `X-Export-Part`, formula cells quoted, every part audited (`action = export`). Names: student-ledger, employee-ledger, day-book, outstanding, monthly-report, class-attendance, attendance, receipt-register, payment-register, sales-register, purchase-register (D-125); trial-balance (`accountType`, `q`), income-expense (`accountType` income|expense), stock-ledger (`variantId`, `q`) (D-126). Salary sheet and exam results stay on their own screens. A4 print at /reports/print/:name |

### Communication, integrations, portal
| Method | Path | Roles | Purpose |
|---|---|---|---|
| GET, POST | /messages, /events | GET all (own); write O,M | |
| GET, PUT | /integrations/sms | O | settings (provider none / mock / http, URL, method, body format, headers and body templates, sender ID, message-id path, daily and per-minute caps); `apiKey` is write-only: encrypted on the server, never returned (answer `keySaved`, `keyHint` "••xy"); left out = keep, `clearKey` removes (D-129) |
| POST | /integrations/sms/test | O | `{ to }` + Idempotency-Key: queue one test message; 3 per 10 minutes (429); 409 `SMS_DISABLED` while off |
| POST | /integrations/sms/webhook-secret | O | new delivery-report secret, shown once in this answer, stored encrypted |
| GET | /sms/status | O,M,A | `{ enabled, provider, mockBlocked, message }`; SMS buttons follow it; Mock on the live app = off (D-132) |
| POST | /sms/process | O | "Process queue now" for the caller's school (same caps and leases) |
| POST | /sms/worker | cron (`X-Cron-Secret` = SMS_CRON_SECRET) | sends every school's queue; no session |
| GET | /outbound-messages | O,M | history `?from&to&status&purpose&q&page`, counts per status; OTP text never returned |
| GET | /messages/announcements/preview | O,M | `?kind=guardians|class|section|staff&classId&sectionId`: people, numbers (each once), shared, opted out, without mobile, will get it |
| POST | /messages/announcements | O,M | `{ audience, text }` + Idempotency-Key: queue one SMS per number; same key = first result |
| GET, POST, DELETE | /sms/opt-outs, /sms/opt-outs/:id | O,M | do-not-SMS list (skipped and counted) |
| POST | /collection-reminders/sms | O,M,A | `{ studentId }` + Idempotency-Key: amount read by the database, SMS queued, reminder logged (channel sms) |
| POST | /webhooks/sms/:hook | provider (HMAC signed) | delivery reports `{ ref, status: sent|delivered|failed, error? }`; `hook` = the school's webhook id; headers X-SMS-Timestamp + X-SMS-Signature (hex HMAC-SHA256 of "timestamp.body"), 5-minute window; status only forward |
| POST | /portal/otp/request | public, rate limited | `{ school, phone }`: one answer for every number ("If this number is registered…"); 429 (3 per number / 10 per IP in 15 minutes, or locked); 503 "Portal is not available" when the portal or SMS is off; the code goes only into the SMS queue (D-130) |
| POST | /portal/otp/verify | public, rate limited | `{ school, phone, code }`: right code → portal session cookie `sf_portal` (httpOnly, SameSite=Strict, Secure in production); wrong / expired / used / unknown → 401 with one message |
| POST | /portal/logout | portal user | ends the session, clears the cookie |
| GET | /portal/me, /portal/attendance, /portal/dues, /portal/receipts, /portal/results, /portal/results/:id, /portal/events | portal user (own children only) | read-only; `studentId` must be a child of the signed-in number (else 404); parts switched off → 403; ended session → 401. Staff sessions are not accepted |
| GET, PUT | /portal-settings | O | portal on/off, portal code, parts shown, session minutes, login counts |
| POST | /portal-settings/revoke | O | sign out every portal session |
| GET | /api/dev/sms-outbox | O, development only | the mock provider's outbox (portal codes included); 404 in production |

### Boarding (Phase 6)
Until built these return `{ "data": { "status": "coming_soon" } }`: none (Phase 6 built every boarding module: T6.1-T6.5).

### Go-live (Phase 7)
| Method | Path | Roles | Purpose |
|---|---|---|---|
| GET, PUT | /cutover | O, A | readiness checks; `PUT { cutoffDate, goLiveDate }` (T7.3, D-141) |
| POST | /cutover/controls | O, A | `{ key, value, note? }` old-system figure; empty removes (T7.3) |
| GET | /calendar/status | any staff | `{ provisional_years[], years[{ bs_year, start_date, month_days[12], provisional, confirmed_by_name, confirmed_at }] }`: the BS years still provisional for this school (D-150) |
| POST | /calendar/confirm | O only | `{ year }`: "I checked BS <year> month lengths against the official calendar"; saves who, when and the 12 lengths; audited; 22023 for a year that is not provisional (D-150) |
| GET | /parallel-run?day= | O, M, A | one day: old software vs SchoolFlow per figure, difference, status (T7.6, D-144) |
| PUT | /parallel-run/review | O only (M, A 403) | `{ day, reviewed }`: the Owner marks a day reviewed or takes it back; audited. GET /parallel-run adds `reversed { student_count, student_total, journal_count, journal_total }` (receipts of the day reversed since, not in the figures) and `reviewed { by, at }`; /parallel-run/days rows add `reviewed`, counts add `reviewed` (D-149) |
| PUT | /parallel-run | O, A | `{ day, key, value, note? }` one old-software figure (count or rupees); empty removes; audited |
| GET | /parallel-run/days?from&to&page&pageSize | O, M, A | the days of a range (≤ 93), newest first, paged, with counts |
| GET, POST | /support-requests | any | `GET ?status=active\|all\|open\|in_progress\|fixed\|closed&page&pageSize`: the Owner all, others their own; `POST { summary, details?, urgency, page? }` → `{ requestNo }` (T7.7, D-145) |
| PATCH | /support-requests/:id | O | `{ status, resolution? }` (fixed / closed need what was done); audited |

## 3. Implementation rules

1. Parse with Zod, check role and scope, call the DB (RPC for money), return the envelope.
2. Never return fields a role should not see (salary in student lists; birth certificate no., IEMIS or blood group to roles that do not need them).
3. Lists are paginated and filtered by `school_id`.
4. Money endpoints have tests for success, repeated idempotency key, wrong role, and closed day or locked state.
5. Return 404, not 403, when the caller must not know a record exists.
