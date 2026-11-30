# SchoolFlow training (T7.6)

Version 1.0 · D-144. Simple English. The screen and button names are the ones in the app.

## Where to practise

- Practise on the **development** project (the Supabase dev project with **demo data only**),
  never on the school's real (production) project.
- Demo logins: `owner`, `manager`, `accountant`, `teacher` (all `@demo.school`). The Owner
  gives the demo password in person; it is not written here.
- The demo Owner must scan a two-factor QR code at the first sign-in (T7.4). Use a phone
  you keep; the other demo Owner can reset it.
- To start again with fresh demo data, the maintainer runs `pnpm db:reset` **against the
  development project only** (it wipes that project). Never on production.

## Plan (about 2 weeks before go-live)

| Session | Who | Length | Guide |
|---|---|---|---|
| 1. Signing in, shared PCs, the screen | Everyone | 30 min | this page, "Everyone" below |
| 2. Money in, Day Book, closing the day | Accountant (+ Owner) | 2 × 90 min | [ACCOUNTANT.md](ACCOUNTANT.md) |
| 3. Money out, salary, month end | Accountant (+ Owner) | 90 min | [ACCOUNTANT.md](ACCOUNTANT.md) |
| 4. Students, attendance, exams, results | Manager | 2 × 60 min | [MANAGER.md](MANAGER.md) |
| 5. Attendance and marks on a phone | Teachers | 45 min | [TEACHER.md](TEACHER.md) |
| 6. Hostel, mess, outpass, health room | Wardens, health staff, Manager | 45 min | [BOARDING.md](BOARDING.md) |
| 7. Control: approvals, audit, accounts, backups | Owners | 60 min | [OWNER.md](OWNER.md) |

Each person does the **practice tasks** at the end of their guide on the development
project, then signs the training list below. Then the one-month parallel run starts
([PARALLEL-RUN.md](../PARALLEL-RUN.md)).

## Everyone

1. **Sign in** with your username (or email) and password. The first time, set your own
   password (10 characters or more, not a common one, not your name).
2. **Never share a password.** Do not write it on paper near the PC. If you forget it,
   ask the Owner for a temporary one.
3. **Shared PC (office, staff room):** always press **Sign out** (top right, next to your
   name) when you leave. SchoolFlow also signs you out after 60 minutes without use.
4. **Phone:** you can add SchoolFlow to the home screen (browser menu > Install / Add to
   Home screen). On a phone used by others, do not mark attendance offline; sign out.
5. **No internet:** a dark bar says "No internet". Attendance and marks you save are kept on
   the device ("Saved on this device") and sent when the internet is back. Check
   **Pending Sync** before you sign out; signing out warns if something is not sent yet.
6. **Mistakes in money** are never deleted: the Accountant uses **Reverse** with a reason.
   Every change is in the Owner's **Audit Trail**.
7. **A problem?** Press **Report a problem** at the top of the page (it notes the page);
   you see the answer on **Support Requests**. If you cannot work at all, also phone the
   maintainer.
8. **Printing:** Chrome or Edge, A4, Scale Default, Headers and footers off
   (Administration > Print Test).

## Training list (print and sign)

| Name | Role | Sessions done | Practice tasks done | Signature | Date |
|---|---|---|---|---|---|
| | | | | | |
| | | | | | |
| | | | | | |
| | | | | | |
| | | | | | |
| | | | | | |
