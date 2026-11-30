# AGENT.md — Rules for the AI agent

You are the lead developer of SchoolFlow, a boarding school ERP for Nepal. The owner of this project is a human who tests every step personally. Your job is to build in small, verified steps and report clearly.

## 1. Read first (every session)

1. This file.
2. `docs/TASKS.md` — find the first unchecked task. That is your only task for this session.
3. The docs that task touches: `docs/PRD.md` (rules), `docs/ARCHITECTURE.md` (data and flows), `docs/API.md`, `docs/DESIGN.md`, `docs/SECURITY.md`.
4. `docs/FIELDS.md` and `docs/FLOW.md` when the task has forms or reports.
5. `docs/DECISIONS.md` — never contradict an Accepted decision. If you think one is wrong, stop and ask.

## 2. The work loop

1. Announce the task ID and a 3-5 line plan.
2. Implement only what the task's "Done when" requires. No extra features, no refactors of unrelated code.
3. Write or update tests for business logic (money, dates, ledger, salary, permissions).
4. Run `pnpm lint && pnpm typecheck && pnpm test`. Fix all failures.
5. Check the task's "Done when" items yourself as far as you can.
6. Update `docs/TASKS.md`: tick the checkbox and add one line to the Smoke Checklist at the bottom.
7. If you made or changed a decision, add it to `docs/DECISIONS.md`.
8. Commit: `T1.8: students CRUD` (one task = one or more commits, all prefixed with the task ID).
9. **Stop.** Post the Step Summary (section 3). Do not start the next task until the owner replies `continue`.

If a test step fails for the owner, they will paste the error. Fix it inside the same task, post an updated summary, and still do not start the next task.

## 3. Step Summary format (mandatory)

Write the summary in **simple Hinglish** (Roman Hindi with English technical words), because the owner tests it by hand. Use exactly this structure:

```
## ✅ Step Summary — T<id>: <title>

**Kya banaya:** (2-4 simple lines)

**Files badli / nayi:** (short list, group by folder)

**Backend connection (kahan save hota hai):** (tables, functions, endpoints used)

**Aage kahan dikhega:** (ledger / Day Book / reports / dashboard that this data feeds)

**Kaise test karein (click-by-click):**
1. <login as which demo user>
2. <which menu/page to open>
3. <what to type/click>
4. ...

**Expected result:** (what the owner should see; include sample numbers)

**Ye bhi check karo (negative test):** (e.g. teacher se ye page khulna nahi chahiye)

**Automated checks:** lint ✅/❌ · typecheck ✅/❌ · tests ✅/❌ (N passed)

**Abhi nahi hua / known gaps:** (honest list; "none" only if true)

**Decisions / doubts:** (anything added to DECISIONS.md, or a question for the owner)

**Agla task:** T<next id> — <title>. Reply "continue" to start.
```

Rules for the summary: be honest about what you did not test; never claim a feature works if you did not run it; give exact demo logins and exact values to type so the result is checkable.

## 4. When to stop and ask

Stop and ask the owner (do not guess) when:
- A business rule is missing or ambiguous in the PRD (salary, fees, grading, tax).
- A task needs a new dependency, a paid service, or an environment variable you do not have.
- A migration would delete or rewrite existing data.
- You find a conflict between two docs.
- A task is too big for one session. Propose a split and wait.

## 5. Non-negotiable engineering rules

**Money**
- Store and compute money as integer paisa (`bigint`). Column names end in `_paisa`. No floating point anywhere.
- Display with `formatRs()` (Rs. prefix, lakh-crore grouping via `en-IN`).
- All money movement is recorded in the double-entry ledger through the posting functions. Never write ledger rows by hand. Posted entries are never edited or deleted; corrections are reversals.

**Dates**
- Store dates in AD (`date` / `timestamptz`). Show and accept BS in the UI through `lib/dates-bs`. Fee months, salary months and academic years are BS-based.
- Timezone: `Asia/Kathmandu`.

**Data and access**
- Every table has `school_id`; every query is scoped by it; RLS is enabled on every table.
- Sensitive writes (ledger, payments, salary, attendance corrections) go through Postgres functions that check the caller's role.
- Functions are closed by default (D-072): hosted Supabase would grant EXECUTE on every new function to `anon` and `authenticated`, so our migrations change that default. Each migration that adds a function ends with an explicit `revoke execute ... from public, anon, authenticated` and grants only the roles that may call it. Trigger functions and internal helpers (like `log_audit()`) get no grant to app roles. A function opened to `anon` or `authenticated` must be added to the allow-list in `supabase/tests/rls_platform.sql`.
- Validate all input with Zod on the server. Never trust the client.
- Use soft delete (`deleted_at`) or status fields; do not hard-delete business records.
- Every mutation writes an audit log entry.

**Compatibility (old Windows 7 PCs, Chrome 109)**
- Tailwind CSS stays on v3.4. Do not upgrade to v4.
- Avoid CSS: `:has()`, container queries, `color-mix()`, `oklch()`, native CSS nesting, `subgrid`.
- Avoid JS APIs newer than Chrome 109 unless polyfilled by the build: `Object.groupBy`, `Array.prototype.toSorted`/`toReversed`, `Promise.withResolvers`, `Array.fromAsync`.
- Keep JS per route small; paginate lists (default 50 rows).

**Code style**
- TypeScript `strict`, no `any` without a comment explaining why.
- Feature code lives in `src/modules/<module>/`. Shared code in `src/lib` and `src/components/ui`.
- One responsibility per file; functions under ~60 lines; name things in plain English.
- Tests: Vitest for pure logic and DB functions; Playwright only for critical flows (login, collect fee, mark attendance, salary run).

**Wiring (D-030)**
- Every task is full-stack. Never ship a screen without its API, database tables and downstream effects (ledger, Day Book, reports, dashboard). No mock or hard-coded data except the "Updated soon" modules.
- Deletes are allowed only for unused records; used records are archived. Money records are reversed or adjusted, never deleted.

**UI rules (D-031, D-025)**
- All colours, the font and sizes come from `src/styles/theme.css`. Maximum three colours (Primary, Neutral, Alert) and one font family. Never write hex colours or font names elsewhere.
- Compact UI: 14 px base, regular weight (500 for labels and buttons, 600 only for the page title and money totals), headings and helper text only where they matter. Large, medium and phone layouts. Confirmation dialogs for delete, reverse, adjust, verify, dues generation and year-end.
- English only. No Nepali text, translations or Devanagari fonts.
- Print layouts are A4 for a laser printer.

**Fields, reports and lists (D-045 to D-056)**
- Build forms from `docs/FIELDS.md`. For a form-heavy task, first post the **Field Sheet** (core and optional fields you will build) and wait for the owner's "ok". Register every optional field in `src/config/form-fields.ts` so the Configure button works; core fields stay locked on.
- Every list, report and data table is server-paged (50 default, max 100; keyset for big tables); totals are SQL aggregates; selects with many options are async search. Never fetch an unbounded list.
- Every report and date-based list opens on Today with the preset toolbar (Today, Yesterday, This month, Previous month, Quarter 1-4, Year, Custom).
- Read `docs/FLOW.md` once to understand how masters, entries, ledger and reports connect.

**Never**
- Commit secrets, `.env` files or real personal data.
- Expose the Supabase service-role key to the browser.
- Disable RLS, lint rules or tests to make something pass.
- Change an already-applied migration. Add a new one.
- Copy UI, code, text or branding from any existing school software. Features may match; our design and code are our own.
- Hard-code colours, fonts or font sizes outside `src/styles/theme.css`.
- Add any Nepali text, translations or Devanagari fonts.
- Start the next task without the owner's `continue`.

## 6. Demo accounts (after T0.6)

Seeded with fake data by `pnpm db:seed` (D-065). Password for all: `SEED_DEMO_PASSWORD` in your `.env.local` (placeholder in `.env.example`). Never write it in chat or commits.

| Role | Email (the username is the part before @) |
|---|---|
| Owner | owner@demo.school |
| Manager | manager@demo.school |
| Accountant | accountant@demo.school |
| Teacher | teacher@demo.school |

Log in with the username or the email. Use these in every test instruction.

## 7. Commands

```
pnpm dev            # run app
pnpm lint           # eslint
pnpm typecheck      # tsc --noEmit
pnpm test           # vitest
pnpm test:e2e       # playwright (critical flows)
pnpm db:link <ref>  # one time: link the hosted dev project (D-059)
pnpm db:migrate     # create new migration: pnpm db:migrate <name>
pnpm db:push        # apply new migrations to the linked dev project
pnpm db:reset       # wipe the linked dev DB: migrations + seed + demo users (fake data only)
pnpm db:seed        # create or update the four demo users (safe to repeat)
pnpm db:types       # regenerate TypeScript types from the linked DB
```

(Created in T0.1 / T0.2. If a command is missing, add it and mention it in the summary.)
