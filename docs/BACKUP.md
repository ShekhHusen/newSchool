# BACKUP — nightly backup and restore drill (T7.1, D-139)

Targets (PRD §7, SECURITY §8): lose at most 24 hours of data; restore within 4 hours; a restore
drill before go-live and every 3 months. Production runs on a **Supabase Cloud paid plan** (owner,
2026-11-28, replacing the earlier VPS idea): Supabase keeps its own daily backups; our nightly
encrypted dump is the second copy in a separate account, under the owner's key.

## How it works
- `pnpm backup:run` (`scripts/backup/backup.mjs`): in ONE repeatable-read snapshot it runs
  `pg_dump --format=custom` and `supabase/backup/fingerprint.sql` (row counts of every table,
  per school the ledger debit / credit totals and a hash of every account balance, counts of
  functions, policies, triggers and a hash of the EXECUTE grants). Both are encrypted with the
  owner's **age public key** and the plain files are deleted. Upload: `daily/` every night,
  `monthly/` the first backup of each month; the newest 30 daily and 12 monthly are kept.
- `pnpm backup:drill` (`scripts/backup/restore-drill.mjs`): decrypts with the **private key**,
  restores into a NEW EMPTY database, runs the fingerprint again and compares: trial balance of
  every school, ledger totals, account balances, every table's rows, functions, policies,
  triggers, grants. Prints the times. Exit 0 = matches.
- `.github/workflows/nightly-backup.yml`: runs the backup every night at 02:02 Nepal time
  (and from the Actions tab). Until the secrets exist it only warns "not configured".

## One-time setup (owner)
1. **Bucket** in a different provider/account from the database (Cloudflare R2, Backblaze B2,
   AWS S3…). Make an access key that can only read / write / delete in that bucket.
2. **Keys** on your own PC: `age-keygen -o schoolflow-backup-key.txt`. The line
   `# public key: age1…` is the public key. Keep the private key file OFFLINE in two places
   (e.g. a USB drive in the office safe and a printed copy). Never put it in GitHub, the app
   or chat. Losing it = the backups cannot be opened.
3. **GitHub secrets** (repository Settings > Secrets and variables > Actions):
   `BACKUP_DATABASE_URL` (direct or session connection, port 5432, not the 6543 transaction
   pooler; a read-only database user is enough), `BACKUP_AGE_RECIPIENT` (the `age1…` public
   key), `BACKUP_S3_BUCKET`, `BACKUP_S3_ENDPOINT` (R2 / B2 / MinIO URL; empty for AWS),
   `BACKUP_S3_REGION` (`auto` for R2), `BACKUP_S3_ACCESS_KEY_ID`,
   `BACKUP_S3_SECRET_ACCESS_KEY`, optional `BACKUP_S3_PREFIX` (default `schoolflow`).
4. Actions > Nightly backup > Run workflow; check the bucket has `daily/` and `monthly/` files.

## Restore drill (before go-live, then every 3 months) and emergency restore
1. Download the newest pair from `daily/` (`schoolflow-…dump.age` and `…fingerprint.json.age`)
   into one folder on the owner's PC (needs PostgreSQL client tools and `age`).
2. Create a new empty database on a PostgreSQL of the same major version or newer.
3. `pnpm backup:drill --dump <file>.dump.age --identity schoolflow-backup-key.txt --target postgres://…/new_db`
4. "RESULT MATCHES" = the drill passed. Write the date, the backup used, the times and who
   ran it in the Progress log (TASKS.md). Any "DOES NOT MATCH" line = stop and investigate.
5. Emergency: the same steps into the replacement database, then point the app at it.

## What the dump does NOT cover (decide before go-live)
- **Uploaded files** (student photos, attachments, logos) live in Supabase Storage, not in the
  database; they need their own copy (bucket sync) — not built yet.
- **Logins:** the app signs users in with Supabase Auth (`auth` schema). The dump contains it;
  restoring logins is done into a Supabase project (Supabase's own restore, or a new project).
  A drill into a plain PostgreSQL proves the school data and the trial balance, not the logins.
- Secrets in the environment (SMS keys, `SMS_ENCRYPTION_KEY`) are not in the database dump;
  keep them in the password manager. Without `SMS_ENCRYPTION_KEY` the saved SMS key must be
  entered again.
