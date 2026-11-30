import { z } from "zod";

/**
 * Settings registry (D-021, ARCHITECTURE §13, PRD §6.4; Field Sheet T1.4).
 * Code reads settings only through `resolveSettings()` / the server helpers; a value
 * missing in `school_settings` means the default here. Money-affecting settings are
 * effective-dated: a change applies from the day it is saved; history keeps the old
 * value (the database keeps one row per day of change).
 */
export type SettingGroup =
  | "security"
  | "backdating"
  | "years"
  | "fees"
  | "receipts"
  | "tax"
  | "salary"
  | "attendance"
  | "approvals";

export const SETTING_GROUPS: { key: SettingGroup; label: string }[] = [
  { key: "security", label: "Login and security" },
  { key: "backdating", label: "Back-dated entries" },
  { key: "years", label: "Years" },
  { key: "fees", label: "Fees" },
  { key: "receipts", label: "Receipts" },
  { key: "tax", label: "VAT and TDS" },
  { key: "salary", label: "Salary" },
  { key: "attendance", label: "Attendance" },
  { key: "approvals", label: "Approvals" },
];

export const WEEKDAYS = [
  "sunday",
  "monday",
  "tuesday",
  "wednesday",
  "thursday",
  "friday",
  "saturday",
] as const;

type Kind =
  | { kind: "integer"; min: number; max: number; unit: string; nullable?: boolean }
  | { kind: "boolean" }
  | { kind: "choice"; options: readonly { value: string | number; label: string }[] }
  | { kind: "weekdays" };

export type SettingDef = Kind & {
  key: string;
  label: string;
  help: string;
  group: SettingGroup;
  /** Effective-dated money rule (D-021). */
  money: boolean;
  default: unknown;
};

const int = (min: number, max: number, unit: string, nullable = false) =>
  ({ kind: "integer", min, max, unit, nullable }) as const;

export const SETTINGS = [
  // Login and security (moved here from src/modules/auth/config.ts in T1.4)
  {
    key: "login_max_failures",
    label: "Failed attempts before lock",
    help: "Wrong passwords inside the window that lock the account.",
    group: "security",
    money: false,
    default: 5,
    ...int(3, 10, "attempts"),
  },
  {
    key: "login_window_minutes",
    label: "Attempt window",
    help: "Failures are counted inside this many minutes.",
    group: "security",
    money: false,
    default: 15,
    ...int(5, 60, "minutes"),
  },
  {
    key: "login_lock_minutes",
    label: "Lock time",
    help: "How long a locked account waits. The Owner can unlock at once.",
    group: "security",
    money: false,
    default: 15,
    ...int(5, 120, "minutes"),
  },
  {
    key: "session_max_hours",
    label: "Session length",
    help: "Everyone signs in again after this many hours.",
    group: "security",
    money: false,
    default: 12,
    ...int(1, 24, "hours"),
  },
  {
    key: "session_idle_minutes",
    label: "Idle logout",
    help: "Signed out after this many minutes without use (shared PCs).",
    group: "security",
    money: false,
    default: 60,
    ...int(5, 240, "minutes"),
  },

  // Back-dated entries (D-040, D-056)
  {
    key: "block_backdated_cash_bank",
    label: "Block back-dated cash and bank entries",
    help: "When on, cash and bank entries can only be dated today.",
    group: "backdating",
    money: false,
    default: false,
    kind: "boolean",
  },
  {
    key: "backdating_requires_reason",
    label: "Reason required for back-dated entries",
    help: "An entry dated before today needs a reason.",
    group: "backdating",
    money: false,
    default: true,
    kind: "boolean",
  },
  {
    key: "backdating_max_days",
    label: "Most days back",
    help: "Leave empty for no limit.",
    group: "backdating",
    money: false,
    default: null,
    ...int(1, 365, "days", true),
  },

  // Years (D-039, D-041)
  {
    key: "next_year_create_days",
    label: "Create next year",
    help: "Days before the year ends when the next fiscal and academic year are created as draft.",
    group: "years",
    money: false,
    default: 15,
    ...int(1, 60, "days before year end"),
  },
  {
    key: "year_end_reminder_days",
    label: "Year-end reminders",
    help: "Days before the year ends when reminders start.",
    group: "years",
    money: false,
    default: 15,
    ...int(1, 60, "days before year end"),
  },

  // Money rules (effective-dated)
  {
    key: "fee_cycle",
    label: "Fee cycle",
    help: "Dues are generated at month end.",
    group: "fees",
    money: true,
    default: "monthly",
    kind: "choice",
    options: [{ value: "monthly", label: "Monthly" }],
  },
  {
    key: "late_fine_enabled",
    label: "Late fine",
    help: "Off until the school uses it.",
    group: "fees",
    money: true,
    default: false,
    kind: "boolean",
  },
  {
    key: "late_fine_rupees",
    label: "Late fine per month (Rs.)",
    help: "Added to a student's dues when earlier dues are still unpaid after the grace days.",
    group: "fees",
    money: true,
    default: 0,
    ...int(0, 100000, "Rs."),
  },
  {
    key: "late_fine_grace_days",
    label: "Grace days before a late fine",
    help: "Days after the due date before the fine applies.",
    group: "fees",
    money: true,
    default: 15,
    ...int(0, 90, "days"),
  },
  {
    key: "receipt_copies_per_page",
    label: "Receipt copies per A4 page",
    help: "One or two copies of each receipt on one A4 sheet.",
    group: "receipts",
    money: true,
    default: 1,
    kind: "choice",
    options: [
      { value: 1, label: "1 copy" },
      { value: 2, label: "2 copies" },
    ],
  },
  // VAT on purchases and TDS on supplier payments (D-053): off until switched on.
  {
    key: "vat_enabled",
    label: "VAT on purchases",
    help: "Shows the VAT box on purchases (posted to VAT Receivable).",
    group: "tax",
    money: true,
    default: false,
    kind: "boolean",
  },
  {
    key: "vat_rate_percent",
    label: "VAT rate",
    help: "Used to suggest the VAT amount; the amount on the supplier's bill is what posts.",
    group: "tax",
    money: true,
    default: 13,
    ...int(0, 50, "%"),
  },
  {
    key: "tds_enabled",
    label: "TDS on supplier payments",
    help: "Shows the TDS box on supplier payments (posted to TDS Payable).",
    group: "tax",
    money: true,
    default: false,
    kind: "boolean",
  },
  {
    key: "salary_basis_days",
    label: "Salary basis days",
    help: "Days used to divide a monthly salary.",
    group: "salary",
    money: true,
    default: "bs_month_days",
    kind: "choice",
    options: [
      { value: "bs_month_days", label: "Calendar days of the BS month" },
      { value: "fixed_30", label: "Fixed 30 days" },
      { value: "working_days", label: "Working days (not weekly off or holiday)" },
    ],
  },
  {
    key: "ssf_employee_percent",
    label: "SSF: employee share",
    help: "Percent of earned basic deducted from staff who opted in to SSF.",
    group: "salary",
    money: true,
    default: 0,
    ...int(0, 50, "%"),
  },
  {
    key: "ssf_employer_percent",
    label: "SSF: school share",
    help: "Percent of earned basic the school adds for SSF staff (only when the school share is on).",
    group: "salary",
    money: true,
    default: 0,
    ...int(0, 50, "%"),
  },
  {
    key: "pf_employee_percent",
    label: "PF: employee share",
    help: "Percent of earned basic deducted from staff who opted in to PF.",
    group: "salary",
    money: true,
    default: 0,
    ...int(0, 50, "%"),
  },
  {
    key: "pf_employer_percent",
    label: "PF: school share",
    help: "Percent of earned basic the school adds for PF staff (only when the school share is on).",
    group: "salary",
    money: true,
    default: 0,
    ...int(0, 50, "%"),
  },
  {
    key: "statutory_employer_share",
    label: "Record the school's SSF / PF share",
    help: "Posts the school share as salary expense and Statutory Payable.",
    group: "salary",
    money: true,
    default: false,
    kind: "boolean",
  },
  {
    key: "daily_wage_paid_holidays",
    label: "Pay daily-wage staff for holidays",
    help: "When off, holidays and weekly offs are unpaid for daily-wage staff unless they worked.",
    group: "salary",
    money: true,
    default: false,
    kind: "boolean",
  },
  {
    key: "owner_approval_reversals_salary",
    label: "Owner approval for reversals and salary runs",
    help: "When on, a reversal or a salary run waits for the Owner.",
    group: "approvals",
    money: true,
    default: false,
    kind: "boolean",
  },

  // Attendance
  {
    key: "weekly_off",
    label: "Weekly off",
    help: "Days marked off automatically.",
    group: "attendance",
    money: false,
    default: ["saturday"],
    kind: "weekdays",
  },
  {
    key: "teacher_attendance_edit_days",
    label: "Teacher attendance edit window",
    help: "How long a teacher may correct own-class attendance. Owner and Manager can edit any day.",
    group: "attendance",
    money: false,
    default: 0,
    kind: "choice",
    options: [
      { value: 0, label: "Same day" },
      { value: 1, label: "1 day" },
      { value: 2, label: "2 days" },
      { value: 3, label: "3 days" },
    ],
  },
] as const satisfies readonly SettingDef[];

export type SettingKey = (typeof SETTINGS)[number]["key"];

/** Every setting with its value type, as code reads them. */
export type Settings = {
  login_max_failures: number;
  login_window_minutes: number;
  login_lock_minutes: number;
  session_max_hours: number;
  session_idle_minutes: number;
  block_backdated_cash_bank: boolean;
  backdating_requires_reason: boolean;
  backdating_max_days: number | null;
  next_year_create_days: number;
  year_end_reminder_days: number;
  fee_cycle: "monthly";
  late_fine_enabled: boolean;
  late_fine_rupees: number;
  late_fine_grace_days: number;
  receipt_copies_per_page: 1 | 2;
  vat_enabled: boolean;
  vat_rate_percent: number;
  tds_enabled: boolean;
  salary_basis_days: "bs_month_days" | "fixed_30" | "working_days";
  ssf_employee_percent: number;
  ssf_employer_percent: number;
  pf_employee_percent: number;
  pf_employer_percent: number;
  statutory_employer_share: boolean;
  daily_wage_paid_holidays: boolean;
  owner_approval_reversals_salary: boolean;
  weekly_off: (typeof WEEKDAYS)[number][];
  teacher_attendance_edit_days: 0 | 1 | 2 | 3;
};

export function settingDef(key: string): SettingDef | undefined {
  return (SETTINGS as readonly SettingDef[]).find((setting) => setting.key === key);
}

/** Zod schema of one setting's value (used for saving and for reading stored values). */
export function valueSchema(def: SettingDef): z.ZodType {
  switch (def.kind) {
    case "integer": {
      const base = z
        .number()
        .int(`${def.label}: use a whole number.`)
        .min(def.min, `${def.label}: at least ${def.min}.`)
        .max(def.max, `${def.label}: at most ${def.max}.`);
      return def.nullable ? base.nullable() : base;
    }
    case "boolean":
      return z.boolean();
    case "choice":
      return z.union(
        def.options.map((option) => z.literal(option.value)) as unknown as [
          z.ZodLiteral<string | number>,
          z.ZodLiteral<string | number>,
        ],
      );
    case "weekdays":
      return z
        .array(z.enum(WEEKDAYS))
        .max(6, "At least one working day is needed.")
        .transform((days) => WEEKDAYS.filter((day) => days.includes(day)));
  }
}

export const DEFAULT_SETTINGS = Object.fromEntries(
  SETTINGS.map((setting) => [setting.key, setting.default]),
) as unknown as Settings;

/**
 * Registry defaults + stored overrides. A stored value that no longer fits the
 * registry (renamed option, narrower range) falls back to the default instead of
 * breaking the app; unknown keys are ignored.
 */
export function resolveSettings(stored: Record<string, unknown> | null | undefined): Settings {
  const result: Record<string, unknown> = { ...DEFAULT_SETTINGS };
  for (const def of SETTINGS as readonly SettingDef[]) {
    if (!stored || !(def.key in stored)) continue;
    const parsed = valueSchema(def).safeParse(stored[def.key]);
    if (parsed.success) result[def.key] = parsed.data;
  }
  return result as Settings;
}

/** PUT /settings body: changed settings only; each value validated by its registry type. */
export const saveSettingsSchema = z
  .object({
    changes: z
      .array(z.object({ key: z.string(), value: z.unknown() }))
      .min(1)
      .max(50),
  })
  .superRefine((body, context) => {
    body.changes.forEach((change, index) => {
      const def = settingDef(change.key);
      if (!def) {
        context.addIssue({
          code: "custom",
          path: ["changes", index, "key"],
          message: "Unknown setting.",
        });
        return;
      }
      const parsed = valueSchema(def).safeParse(change.value);
      if (!parsed.success) {
        context.addIssue({
          code: "custom",
          path: [change.key],
          message: parsed.error.issues[0]?.message ?? `${def.label}: not a valid value.`,
        });
      }
    });
  })
  .transform((body) =>
    body.changes.map((change) => ({
      key: change.key,
      value: valueSchema(settingDef(change.key)!).parse(change.value) as unknown,
    })),
  );
