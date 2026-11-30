// T7.1 backups (D-139): pure helpers shared by backup.mjs, restore-drill.mjs and their tests.
// No I/O here.

export const DAILY_KEEP = 30;
export const MONTHLY_KEEP = 12;
const NAME = /^schoolflow-(\d{4}-\d{2}-\d{2})T(\d{6})Z\.dump\.age$/;

/** "schoolflow-2026-11-27T201500Z" for a UTC time (the files add .dump.age / .fingerprint.json.age). */
export function backupBaseName(date) {
  const iso = date.toISOString(); // 2026-11-27T20:15:00.123Z
  return `schoolflow-${iso.slice(0, 10)}T${iso.slice(11, 13)}${iso.slice(14, 16)}${iso.slice(17, 19)}Z`;
}

/** The date part ("2026-11-27") of a dump file name, or null for any other file. */
export function dumpDate(name) {
  const match = NAME.exec(name);
  return match ? match[1] : null;
}

/**
 * What to keep after today's backup. `daily` and `monthly` are the dump file names already
 * stored (without today's). Today's dump is always stored in daily/; it is also copied to
 * monthly/ when no monthly copy of this calendar month exists. The newest 30 daily and 12
 * monthly dumps are kept; older ones are deleted together with their fingerprint files.
 */
export function planRetention({ daily, monthly, today }, keep = { daily: DAILY_KEEP, monthly: MONTHLY_KEEP }) {
  const dumps = (list) => list.filter((name) => dumpDate(name) !== null).sort();
  const month = dumpDate(today)?.slice(0, 7);
  const monthlyNeeded = !dumps(monthly).some((name) => dumpDate(name)?.slice(0, 7) === month);
  const allDaily = dumps([...daily, today]);
  const allMonthly = dumps(monthlyNeeded ? [...monthly, today] : monthly);
  const old = (list, count) => list.slice(0, Math.max(0, list.length - count));
  const withFingerprint = (names) => names.flatMap((name) => [name, name.replace(/\.dump\.age$/, ".fingerprint.json.age")]);
  return {
    monthlyNeeded,
    deleteDaily: withFingerprint(old(allDaily, keep.daily)),
    deleteMonthly: withFingerprint(old(allMonthly, keep.monthly)),
  };
}

/** Never print a connection string with its password. */
export function redactUrl(text) {
  return String(text).replace(/(postgres(?:ql)?:\/\/[^:/@\s]+):[^@\s]+@/gi, "$1:[hidden]@");
}

/** What the backup job needs; returns the list of problems (empty = ready). */
export function checkBackupEnv(env, { local }) {
  const problems = [];
  if (!env.BACKUP_DATABASE_URL) problems.push("BACKUP_DATABASE_URL is not set (the direct or session connection, not the transaction pooler).");
  else if (!/^postgres(ql)?:\/\//.test(env.BACKUP_DATABASE_URL)) problems.push("BACKUP_DATABASE_URL must start with postgres:// or postgresql://.");
  if (!/^age1[0-9a-z]{58}$/.test(env.BACKUP_AGE_RECIPIENT ?? "")) problems.push("BACKUP_AGE_RECIPIENT must be an age public key (age1…).");
  if (!local) {
    if (!env.BACKUP_S3_BUCKET) problems.push("BACKUP_S3_BUCKET is not set.");
    if (!env.AWS_ACCESS_KEY_ID || !env.AWS_SECRET_ACCESS_KEY) problems.push("AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY are not set (the bucket's access keys).");
  }
  return problems;
}

/**
 * Compares the restored database's fingerprint with the one taken in the backup's snapshot.
 * Returns the differences (empty = the restore matches), trial balance first.
 */
export function compareFingerprints(source, restored) {
  const problems = [];
  const bySchool = new Map((restored.schools ?? []).map((row) => [row.school_id, row]));
  for (const school of source.schools ?? []) {
    const copy = bySchool.get(school.school_id);
    if (!copy) {
      problems.push(`school ${school.school_id}: missing after the restore`);
      continue;
    }
    if (!copy.balanced) problems.push(`school ${school.school_id}: trial balance does not balance after the restore`);
    for (const key of ["debit_paisa", "credit_paisa", "journal_lines", "accounts_md5"]) {
      if (String(copy[key]) !== String(school[key])) {
        problems.push(`school ${school.school_id}: ${key} ${school[key]} → ${copy[key]}`);
      }
    }
  }
  if ((restored.schools ?? []).length !== (source.schools ?? []).length) {
    problems.push(`schools: ${(source.schools ?? []).length} → ${(restored.schools ?? []).length}`);
  }
  const tables = new Set([...Object.keys(source.tables ?? {}), ...Object.keys(restored.tables ?? {})]);
  for (const table of [...tables].sort()) {
    const before = source.tables?.[table];
    const after = restored.tables?.[table];
    if (before !== after) problems.push(`table ${table}: ${before ?? "missing"} rows → ${after ?? "missing"}`);
  }
  for (const key of ["functions", "policies", "triggers", "grants_md5"]) {
    if (String(source.objects?.[key]) !== String(restored.objects?.[key])) {
      problems.push(`${key}: ${source.objects?.[key]} → ${restored.objects?.[key]}`);
    }
  }
  return problems;
}

/** The trial balance line of the report: every school balanced and the totals. */
export function trialBalanceSummary(fingerprint) {
  const schools = fingerprint.schools ?? [];
  const debit = schools.reduce((sum, row) => sum + BigInt(row.debit_paisa), 0n);
  const credit = schools.reduce((sum, row) => sum + BigInt(row.credit_paisa), 0n);
  return {
    schools: schools.length,
    balanced: schools.every((row) => row.balanced),
    debitPaisa: debit.toString(),
    creditPaisa: credit.toString(),
  };
}
