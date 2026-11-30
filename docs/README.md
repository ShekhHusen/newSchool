# SchoolFlow — Boarding School ERP (working title)

One system for a boarding school in Nepal: students, academics, attendance, fees and accounts, employees and salary, inventory, communication, and (later) hostel.

It replaces two separate software products (one for accounts, one for academics). Target scale: about 2,000 students and 50 teachers. Currency is Rs. (NPR). It must work on desktop (including old Windows 7 PCs limited to Chrome 109), Android and iOS, as a responsive web app / PWA.

## Status

`docs/TASKS.md` is the single source of truth for progress. Check it first.

## Documentation map

| File | Purpose |
|---|---|
| `AGENT.md` | Rules the AI agent follows every session (read first) |
| `docs/PRD.md` | What we are building and for whom; roles and permissions; business rules |
| `docs/ARCHITECTURE.md` | Tech stack, data model, ledger flows, caching, folder structure |
| `docs/TASKS.md` | Ordered build plan with acceptance criteria; progress checkboxes |
| `docs/DECISIONS.md` | Decision log (why we chose what we chose; open questions) |
| `docs/API.md` | API conventions and endpoint list with role access |
| `docs/DESIGN.md` | UI/UX rules, layout, components, print styles |
| `docs/FIELDS.md` | Screen-wise field inventory: core, optional (Configure), new |
| `docs/GRADING.md` | Phase 3 grading, results, marksheet and admit card rules, with a worked example |
| `docs/FLOW.md` | One-page flow: masters, entries, ledger, reports |
| `docs/SECURITY.md` | Access control, data protection, money integrity, backups |
| `docs/USER-MANUAL.md` | Hinglish step-by-step manual for every role (training handout) |

## Tech stack (summary)

Next.js (App Router) + TypeScript (strict) + Tailwind CSS 3.4 (pinned, see D-010) + Supabase (PostgreSQL, Auth, Row Level Security) + TanStack Query + Zod. Package manager: pnpm. Tests: Vitest, Playwright (critical flows only).

## Getting started

Filled in by tasks T0.1 and T0.2. Expected commands:

```
pnpm install
copy .env.example .env.local   # then paste the dev project URL and keys
pnpm exec supabase login       # one time, opens the browser
pnpm db:link <project-ref>     # one time, asks for the dev DB password
pnpm db:push                   # applies migrations to the dev project
pnpm db:seed                   # demo users; set SEED_DEMO_PASSWORD in .env.local first
pnpm dev
pnpm lint && pnpm typecheck && pnpm test
```

## Working with an AI agent

1. Put `AGENT.md` and `README.md` in the repo root, and the other files in `/docs`.
2. If you use Claude Code, also copy `AGENT.md` to `CLAUDE.md`. Other tools read `AGENTS.md`; copy it there if needed.
3. Start each session with: "Read AGENT.md and continue with the next unchecked task in docs/TASKS.md."
4. The agent does exactly one task, then stops and gives a Step Summary (format in `AGENT.md`). You test using that summary, then reply `continue`, or paste any error.

## Conventions

- Money is stored as integer paisa (1 Rs = 100 paisa). Never floats.
- Dates are stored in AD; shown in BS (Bikram Sambat) in the UI.
- Every table has `school_id`.
- English only: no Nepali text anywhere (D-025).
- Fiscal and academic year run Baisakh 1 to end of Chaitra (D-026).
- All colours and the font live in `src/styles/theme.css` (three colours, one font; D-031).
- Every feature is wired end to end: screen, API, database, reports (D-030).
- No real student or employee data in development. Seed data is fake.

## Ownership

Source code ownership, hosting responsibility and maintenance terms: to be set in the client agreement (see `docs/DECISIONS.md` D-013).
