# Break-glass: when no Owner can sign in

Version 1.1 (T7.4, D-142; S6 recovery update D-157; SECURITY §2, PRD FR-9a). §0 is for the
**Owners**; §1-4 are for the **maintainer** only.

Normal recovery comes first (§0). Break-glass is for the rare day when **no** Owner can sign
in (both phones lost, one Owner abroad, the other locked out).

## 0. Normal recovery: the second Owner (no maintainer needed)

The school keeps at least **two active Owners** (the dashboard and the cut-over checks warn
when there is one). Owner A lost the phone (or the authenticator app), or forgot the password.

1. Owner A **calls** Owner B (in person or by phone — never only a message: B must be sure it
   is A).
2. Owner B signs in (password + code from B's own phone) → Administration > Account Access.
3. A's row → ⋯ → **Reset two-factor** → confirm. A's authenticators are removed; A must enrol
   again at the next sign-in. (Nobody can reset their **own** two-factor: "another Owner must
   reset your two-factor".)
4. If A also forgot the password: same row → ⋯ → **Reset password** → B reads the temporary
   password to A **by phone** (it is shown once; never send it by SMS, chat or e-mail).
5. If A's row shows **Locked** ("Locked from N places"): ⋯ → **Unlock** (all places at once).
6. A signs in → (sets a new password) → scans the new QR code with the authenticator app →
   enters the code. Done.
7. Both check Administration > Audit trail: `reset_mfa` (and `reset_password`, `unlock`) by B
   for A, with time and IP.

**If it was not A who asked:** B does nothing, tells A on the known number, and writes it
down. A reset is only for a person B has spoken to.

## 1. Before anything: confirm who is asking

1. The request must come from a person named as an Owner in the maintenance agreement.
2. **Call back** on the phone number written in the maintenance agreement — never a number
   given in the request, an SMS, WhatsApp or e-mail that asked for the reset.
3. Ask for two things only the school knows (agreed in the maintenance agreement, for
   example the school's PAN number and the date of the last fee collection day).
4. If anything does not match, stop. Write down what happened and tell the other Owner.
5. Give the request a reference (`BG-<year>-<number>`) and write it in the maintenance log
   with the time, the caller and the reason.

## 2. Run it (maintainer's own computer)

The service-role key is needed. It stays on the maintainer's computer (password manager),
never in the repository, never on the school's PCs, never in chat.

```bash
export BREAK_GLASS_SUPABASE_URL=https://<project>.supabase.co
export BREAK_GLASS_SERVICE_ROLE_KEY=...        # paste from the password manager
# 1. Check only: confirms the username is an active Owner. Nothing changes.
node scripts/break-glass.mjs --username <owner> --reference BG-2084-001 --reason "Both Owners lost their phones"
# 2. Do it:
node scripts/break-glass.mjs --username <owner> --reference BG-2084-001 --reason "Both Owners lost their phones" --yes
unset BREAK_GLASS_SERVICE_ROLE_KEY
```

What the script does, in this order (it stops at the first problem):

1. `break_glass_record(..., check_only => true)`: the username exists in one school, is
   active and an Owner. Otherwise nothing is touched.
2. Removes the Owner's authenticators (Auth admin API).
3. Sets a random temporary password (16 characters, no look-alike letters).
4. `break_glass_record(...)`: the password must be changed at the next sign-in (this also
   stops every open session of that Owner reading data), **every** login lock of the Owner is
   lifted (all places, D-153), and an
   audit entry `break_glass` is written with the reference, the reason and the number of
   authenticators removed (no signed-in user; IP `maintainer`).

## 3. After

1. Tell the Owner the temporary password **by phone** (the call-back number). Do not send it.
2. The Owner signs in → sets a new password → scans a new QR code (two-factor).
3. The Owner opens Administration > Audit trail and sees the `break_glass` entry.
4. The Owner resets the other Owner's two-factor if needed (Account Access).
5. Close the reference in the maintenance log; write a short note in DECISIONS.md if
   something must change (SECURITY §9).

## 4. Drill (test on a copy, never on the school's data)

Done before go-live (T7.4) and once a year:

- **Database part** — `supabase/tests/two_factor.sql` (in `pnpm db:test`): refused for a
  non-Owner, an unknown or ambiguous username and without a reference/reason; check-only
  changes nothing; the real run sets the forced password change, lifts the lock, audits
  `break_glass`; the next sign-in must change the password and enrol; the other Owners see
  it. Run on local PostgreSQL by the agent (2026-11-28): passed.
- **Script part** — `scripts/tests/break-glass.test.ts` (order of steps, nothing touched on
  a refusal or without `--yes`, temporary password format, no key in the file): passed.
- **Full drill on a copy (owner + maintainer):** restore the latest backup into a separate
  Supabase project (docs/BACKUP.md), create a test Owner there with two-factor, run the two
  commands above against **that** project, sign in with the temporary password, enrol again,
  find the audit entry. Record the date, who did it and the time taken here:

| Date | Copy (project) | Maintainer | Owner | Minutes | Result |
|---|---|---|---|---|---|
| | | | | | |

## 5. Recovery codes: why there are none (advice, D-157)

Many services give 8–10 one-time **recovery codes** at enrolment. SchoolFlow does not, on
purpose:

- **Supabase's TOTP gives the session `aal2` only for a correct authenticator code.** The
  database asks an Owner's session for `aal2` (D-142). An app-made recovery code cannot raise
  the session to `aal2`; it could only make the server (service role) **remove** the Owner's
  authenticator — a self-service break-glass that anyone with the password and one code could
  use, with no second person involved.
- **Codes are kept badly in a school office** (a printout in a drawer, a photo on a shared
  phone). Whoever finds them, with the password, owns the school's accounts.
- **The school already has two people-based paths:** the second Owner (§0, minutes) and the
  maintainer's break-glass with a call-back (§1-3, same day). Both leave an audit row and
  involve a person who knows the Owner.

**What each Owner does instead (no code needed):**
1. At enrolment, scan the QR code with the authenticator on **two devices**: the own phone
   and a backup device kept locked at home (an old phone with a screen lock). Both show the
   same codes. If the main phone is lost, the backup still signs in; then reset two-factor
   with the other Owner (§0) so the lost phone no longer works.
2. Keep **two active Owners** at all times (the dashboard warns at one).
3. Keep the password in a password manager or a sealed envelope in the school safe — never
   with the backup device.

**When recovery codes would make sense:** a school with only one Owner who cannot have a
second (not allowed today, SECURITY §2), or if Supabase later offers recovery codes that raise
the session to `aal2` itself. Then decide again (new D-number); do not build app-side codes.
