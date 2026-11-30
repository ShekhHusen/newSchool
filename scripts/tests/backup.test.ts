import { describe, expect, it } from "vitest";
import {
  backupBaseName,
  checkBackupEnv,
  compareFingerprints,
  dumpDate,
  planRetention,
  redactUrl,
  trialBalanceSummary,
} from "../backup/lib.mjs";

/*
 * T7.1 (D-139): naming, retention (30 daily + 12 monthly), secrets never printed, the env
 * check, and the restore comparison (trial balance first). The real dump / restore was run
 * on a local PostgreSQL (see the T7.1 note in TASKS.md); this tests the pure parts.
 */
const name = (day: string) => `schoolflow-${day}T201500Z.dump.age`;
const days = (from: number, count: number, month = "2026-10") =>
  Array.from({ length: count }, (_, index) => name(`${month}-${String(from + index).padStart(2, "0")}`));
const KEY = `age1${"q".repeat(58)}`;

describe("backup names", () => {
  it("UTC time in the name; the date is read back; other files are ignored", () => {
    expect(backupBaseName(new Date("2026-11-27T20:15:07.900Z"))).toBe("schoolflow-2026-11-27T201507Z");
    expect(dumpDate("schoolflow-2026-11-27T201507Z.dump.age")).toBe("2026-11-27");
    expect(dumpDate("schoolflow-2026-11-27T201507Z.fingerprint.json.age")).toBeNull();
    expect(dumpDate("notes.txt")).toBeNull();
  });
});

describe("retention: 30 daily and 12 monthly", () => {
  it("keeps the newest 30 daily dumps (with their fingerprints) and copies the first of a month", () => {
    const plan = planRetention({ daily: days(1, 30), monthly: [], today: name("2026-11-01") });
    expect(plan.monthlyNeeded).toBe(true);
    expect(plan.deleteDaily).toEqual([
      name("2026-10-01"),
      "schoolflow-2026-10-01T201500Z.fingerprint.json.age",
    ]);
    expect(plan.deleteMonthly).toEqual([]);
  });
  it("no second monthly copy in the same month; nothing deleted under 30", () => {
    const plan = planRetention({ daily: days(1, 5, "2026-11"), monthly: [name("2026-11-01")], today: name("2026-11-06") });
    expect(plan).toEqual({ monthlyNeeded: false, deleteDaily: [], deleteMonthly: [] });
  });
  it("keeps 12 monthly copies: the 13th month removes the oldest", () => {
    const monthly = Array.from({ length: 12 }, (_, index) => name(`2025-${String(index + 1).padStart(2, "0")}-01`));
    const plan = planRetention({ daily: [], monthly, today: name("2026-01-01") });
    expect(plan.monthlyNeeded).toBe(true);
    expect(plan.deleteMonthly).toEqual([name("2025-01-01"), "schoolflow-2025-01-01T201500Z.fingerprint.json.age"]);
  });
  it("unknown files in the folders are never deleted", () => {
    const plan = planRetention({ daily: [...days(1, 31), "README.txt"], monthly: ["keep-me.txt"], today: name("2026-11-02") });
    expect([...plan.deleteDaily, ...plan.deleteMonthly].some((file) => !file.startsWith("schoolflow-"))).toBe(false);
  });
});

describe("secrets and configuration", () => {
  it("a connection string is printed without its password", () => {
    const text = "could not connect to postgresql://postgres.abc:S3cr3t-pass@db.example.com:5432/postgres";
    expect(redactUrl(text)).toBe("could not connect to postgresql://postgres.abc:[hidden]@db.example.com:5432/postgres");
    expect(redactUrl(text)).not.toContain("S3cr3t");
  });
  it("lists what is missing: URL, age public key, bucket and keys (not for a local folder)", () => {
    expect(checkBackupEnv({}, { local: false })).toHaveLength(4);
    expect(checkBackupEnv({ BACKUP_DATABASE_URL: "postgres://x", BACKUP_AGE_RECIPIENT: KEY }, { local: true })).toEqual([]);
    expect(checkBackupEnv({ BACKUP_DATABASE_URL: "mysql://x", BACKUP_AGE_RECIPIENT: "AGE-SECRET-KEY-1ABC" }, { local: true })).toHaveLength(2);
    expect(
      checkBackupEnv(
        { BACKUP_DATABASE_URL: "postgres://x", BACKUP_AGE_RECIPIENT: KEY, BACKUP_S3_BUCKET: "b", AWS_ACCESS_KEY_ID: "fake", AWS_SECRET_ACCESS_KEY: "fake" },
        { local: false },
      ),
    ).toEqual([]);
  });
});

describe("restore comparison", () => {
  const source = {
    tables: { "public.journal_lines": 120, "public.students": 2010 },
    schools: [{ school_id: "s1", debit_paisa: 500, credit_paisa: 500, balanced: true, journal_lines: 4, accounts_md5: "abc" }],
    objects: { functions: 593, policies: 109, triggers: 87, grants_md5: "g" },
  };
  it("an identical restore matches and the trial balance is summed", () => {
    expect(compareFingerprints(source, structuredClone(source))).toEqual([]);
    expect(trialBalanceSummary(source)).toEqual({ schools: 1, balanced: true, debitPaisa: "500", creditPaisa: "500" });
  });
  it("a changed amount, a lost row, a missing school or changed grants are all reported", () => {
    const changed = structuredClone(source);
    changed.schools = [{ ...source.schools[0]!, debit_paisa: 600, balanced: false, accounts_md5: "zzz" }];
    changed.tables["public.students"] = 2009;
    changed.objects.grants_md5 = "h";
    const problems = compareFingerprints(source, changed);
    expect(problems).toContain("school s1: trial balance does not balance after the restore");
    expect(problems).toContain("school s1: debit_paisa 500 → 600");
    expect(problems).toContain("table public.students: 2010 rows → 2009");
    expect(problems).toContain("grants_md5: g → h");
    expect(compareFingerprints(source, { ...source, schools: [] })).toContain("school s1: missing after the restore");
  });
});
