import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { DEFAULT_SETTINGS, SETTINGS, resolveSettings, saveSettingsSchema } from "@/config/settings";
import { BS_MIN_YEAR, bsDaysInMonth, bsToAd } from "@/lib/dates-bs";
import { checkEntryDate } from "../backdating";
import { imagePath, imageUploadSchema, pickViewYear } from "../schemas";

describe("settings registry (D-021, Field Sheet T1.4)", () => {
  it("has the approved defaults", () => {
    expect(DEFAULT_SETTINGS).toEqual({
      login_max_failures: 5,
      login_window_minutes: 15,
      login_lock_minutes: 15,
      session_max_hours: 12,
      session_idle_minutes: 60,
      block_backdated_cash_bank: false,
      backdating_requires_reason: true,
      backdating_max_days: null,
      next_year_create_days: 15,
      year_end_reminder_days: 15,
      fee_cycle: "monthly",
      late_fine_enabled: false,
      late_fine_rupees: 0,
      late_fine_grace_days: 15,
      receipt_copies_per_page: 1,
      vat_enabled: false,
      vat_rate_percent: 13,
      tds_enabled: false,
      salary_basis_days: "bs_month_days",
      ssf_employee_percent: 0,
      ssf_employer_percent: 0,
      pf_employee_percent: 0,
      pf_employer_percent: 0,
      statutory_employer_share: false,
      daily_wage_paid_holidays: false,
      owner_approval_reversals_salary: false,
      weekly_off: ["saturday"],
      teacher_attendance_edit_days: 0,
    });
  });

  it("marks exactly the money rules as effective-dated", () => {
    expect(SETTINGS.filter((s) => s.money).map((s) => s.key)).toEqual([
      "fee_cycle",
      "late_fine_enabled",
      "late_fine_rupees",
      "late_fine_grace_days",
      "receipt_copies_per_page",
      "vat_enabled",
      "vat_rate_percent",
      "tds_enabled",
      "salary_basis_days",
      "ssf_employee_percent",
      "ssf_employer_percent",
      "pf_employee_percent",
      "pf_employer_percent",
      "statutory_employer_share",
      "daily_wage_paid_holidays",
      "owner_approval_reversals_salary",
    ]);
  });

  it("has unique keys that fit the database check", () => {
    const keys = SETTINGS.map((s) => s.key);
    expect(new Set(keys).size).toBe(keys.length);
    for (const key of keys) expect(key).toMatch(/^[a-z][a-z0-9_]{1,62}$/);
  });

  it("fills defaults and ignores stored values that no longer fit", () => {
    const settings = resolveSettings({
      login_max_failures: 7,
      session_idle_minutes: 9999,
      receipt_copies_per_page: 3,
      unknown_key: true,
    });
    expect(settings.login_max_failures).toBe(7);
    expect(settings.session_idle_minutes).toBe(60);
    expect(settings.receipt_copies_per_page).toBe(1);
    expect(settings).not.toHaveProperty("unknown_key");
  });

  it("validates saves against each setting's range and options", () => {
    const ok = saveSettingsSchema.safeParse({
      changes: [
        { key: "session_idle_minutes", value: 30 },
        { key: "backdating_max_days", value: null },
        { key: "weekly_off", value: ["saturday", "sunday"] },
        { key: "block_backdated_cash_bank", value: true },
      ],
    });
    expect(ok.success && ok.data).toEqual([
      { key: "session_idle_minutes", value: 30 },
      { key: "backdating_max_days", value: null },
      { key: "weekly_off", value: ["sunday", "saturday"] },
      { key: "block_backdated_cash_bank", value: true },
    ]);
    const bad = saveSettingsSchema.safeParse({
      changes: [
        { key: "login_max_failures", value: 2 },
        { key: "session_max_hours", value: null },
        { key: "receipt_copies_per_page", value: 3 },
        {
          key: "weekly_off",
          value: [
            ...["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"],
          ],
        },
        { key: "nope", value: 1 },
      ],
    });
    expect(bad.success).toBe(false);
    expect(bad.error!.issues.map((issue) => issue.path.join("."))).toEqual(
      expect.arrayContaining([
        "login_max_failures",
        "session_max_hours",
        "receipt_copies_per_page",
        "weekly_off",
        "changes.4.key",
      ]),
    );
  });
});

describe("no hard-coded configurable value (ARCHITECTURE §13)", () => {
  const files: string[] = [];
  const walk = (dir: string) => {
    for (const name of readdirSync(dir)) {
      const path = join(dir, name);
      if (statSync(path).isDirectory()) {
        if (name !== "tests") walk(path);
      } else if (/\.(ts|tsx)$/.test(name)) files.push(path);
    }
  };
  walk("src");

  it("auth code reads the login and session limits from settings", () => {
    const offenders = files.filter((file) =>
      /AUTH_LIMITS\.(maxFailures|windowMinutes|lockMinutes|sessionHours|idleMinutes)\b/.test(
        readFileSync(file, "utf8"),
      ),
    );
    expect(offenders).toEqual([]);
    const config = readFileSync("src/modules/auth/config.ts", "utf8");
    expect(config).not.toMatch(/\b(maxFailures|lockMinutes|sessionHours|idleMinutes):/);
  });
});

describe("checkEntryDate (D-040, D-056)", () => {
  const settings = {
    block_backdated_cash_bank: false,
    backdating_requires_reason: true,
    backdating_max_days: null,
  };
  const today = "2026-11-25";

  it("accepts today without a reason and refuses the future", () => {
    expect(checkEntryDate({ entryDate: today, today, cashOrBank: true, settings })).toEqual({
      ok: true,
      backdated: false,
    });
    expect(
      checkEntryDate({ entryDate: "2026-11-26", today, cashOrBank: false, settings }),
    ).toMatchObject({ code: "FUTURE_DATE" });
  });

  it("needs a reason for an earlier date (setting on by default)", () => {
    expect(
      checkEntryDate({ entryDate: "2026-11-20", today, cashOrBank: false, settings }),
    ).toMatchObject({ code: "REASON_REQUIRED" });
    expect(
      checkEntryDate({
        entryDate: "2026-11-20",
        today,
        cashOrBank: false,
        reason: "bill came late",
        settings,
      }),
    ).toEqual({ ok: true, backdated: true });
    expect(
      checkEntryDate({
        entryDate: "2026-11-20",
        today,
        cashOrBank: false,
        settings: { ...settings, backdating_requires_reason: false },
      }),
    ).toEqual({ ok: true, backdated: true });
  });

  it("blocks back-dated cash and bank entries only when the setting is on", () => {
    const blocked = { ...settings, block_backdated_cash_bank: true };
    expect(
      checkEntryDate({
        entryDate: "2026-11-24",
        today,
        cashOrBank: true,
        reason: "x late",
        settings: blocked,
      }),
    ).toMatchObject({ code: "BACKDATE_BLOCKED" });
    expect(
      checkEntryDate({
        entryDate: "2026-11-24",
        today,
        cashOrBank: false,
        reason: "credit bill",
        settings: blocked,
      }),
    ).toEqual({ ok: true, backdated: true });
    expect(
      checkEntryDate({
        entryDate: "2026-11-24",
        today,
        cashOrBank: true,
        reason: "x late",
        settings,
      }),
    ).toEqual({ ok: true, backdated: true });
  });

  it("applies the optional days-back limit", () => {
    const limited = { ...settings, backdating_max_days: 7 };
    expect(
      checkEntryDate({
        entryDate: "2026-11-18",
        today,
        cashOrBank: false,
        reason: "late bill",
        settings: limited,
      }),
    ).toEqual({ ok: true, backdated: true });
    expect(
      checkEntryDate({
        entryDate: "2026-11-17",
        today,
        cashOrBank: false,
        reason: "late bill",
        settings: limited,
      }),
    ).toMatchObject({ code: "TOO_FAR_BACK" });
  });
});

describe("bs_years in the T1.4 migration (D-060)", () => {
  it("matches the app's BS calendar for every year", () => {
    const sql = readFileSync(
      "supabase/migrations/20261126050000_organization_settings.sql",
      "utf8",
    );
    const rows = [...sql.matchAll(/\((\d{4}), '(\d{4}-\d{2}-\d{2})', '(\d{4}-\d{2}-\d{2})'\)/g)];
    // This migration holds 2000-2083; later years come in later migrations (D-150).
    expect(rows.length).toBe(2083 - BS_MIN_YEAR + 1);
    for (const [, year, start, end] of rows) {
      const y = Number(year);
      expect(start).toBe(bsToAd(`${y}-01-01`));
      expect(end).toBe(bsToAd(`${y}-12-${String(bsDaysInMonth(y, 12)).padStart(2, "0")}`));
    }
  });
});

describe("school images and view year", () => {
  it("puts images in the school's own folder", () => {
    expect(imagePath("s-1", "logo", "image/png", "abc")).toBe("s-1/logo-abc.png");
    expect(imagePath("s-1", "stamp", "image/jpeg", "abc")).toBe("s-1/stamp-abc.jpg");
  });

  it("accepts only PNG/JPG up to 2 MB", () => {
    expect(
      imageUploadSchema.safeParse({ kind: "logo", contentType: "image/png", size: 2 * 1024 * 1024 })
        .success,
    ).toBe(true);
    expect(
      imageUploadSchema.safeParse({
        kind: "logo",
        contentType: "image/png",
        size: 2 * 1024 * 1024 + 1,
      }).success,
    ).toBe(false);
    expect(
      imageUploadSchema.safeParse({ kind: "logo", contentType: "image/gif", size: 10 }).success,
    ).toBe(false);
    expect(
      imageUploadSchema.safeParse({ kind: "banner", contentType: "image/png", size: 10 }).success,
    ).toBe(false);
  });

  it("views the chosen year, else the one containing today", () => {
    const years = [
      { id: "b", start_date: "2026-04-14", end_date: "2027-04-13" },
      { id: "a", start_date: "2025-04-14", end_date: "2026-04-13" },
    ];
    expect(pickViewYear(years, "a", "2026-11-25")?.id).toBe("a");
    expect(pickViewYear(years, "gone", "2026-11-25")?.id).toBe("b");
    expect(pickViewYear(years, null, "2030-01-01")).toBeNull();
  });
});
