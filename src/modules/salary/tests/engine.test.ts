import { describe, expect, it } from "vitest";
import {
  basisDays,
  calculateRun,
  calculateSlip,
  recoverAdvances,
  type EmployeeInput,
  type EngineSettings,
  type Mark,
  type MonthDay,
  type Structure,
} from "../engine";

/** A month of `length` days from 2026-04-14 (Baisakh 2083 has 31); every 7th day from day 7 is a weekly off. */
function month(length = 31, offEvery = 7): MonthDay[] {
  const start = Date.UTC(2026, 3, 14);
  return Array.from({ length }, (_, index) => ({
    date: new Date(start + index * 86_400_000).toISOString().slice(0, 10),
    off: (index + 1) % offEvery === 0,
  }));
}

const SETTINGS: EngineSettings = {
  basis: "bs_month_days",
  ssfEmployeePercent: 11,
  ssfEmployerPercent: 20,
  pfEmployeePercent: 10,
  pfEmployerPercent: 10,
  employerShare: false,
  dailyWagePaidHolidays: false,
};

const STRUCTURE: Structure = {
  id: "s1",
  pay_basis: "monthly",
  basic_paisa: 2_500_000,
  components: [{ name: "Allowance", kind: "earning", amount_paisa: 500_000 }],
  ssf_opt_in: false,
  pf_opt_in: false,
  monthly_tax_paisa: 0,
};

/** Marks every day: days off as Holiday, others Present, with `overrides` by day number (1-based). */
function marks(days: MonthDay[], overrides: Record<number, Partial<Mark>> = {}): Mark[] {
  return days.map((day, index) => ({
    date: day.date,
    factor: 1,
    holiday: day.off,
    ...overrides[index + 1],
  }));
}

function employee(days: MonthDay[], patch: Partial<EmployeeInput> = {}): EmployeeInput {
  return {
    id: "e1",
    code: "EMP-1",
    full_name: "Ram Thapa",
    joined_on: "2020-01-01",
    left_on: null,
    structure: STRUCTURE,
    attendance: marks(days),
    adjustments: [],
    advances: [],
    ...patch,
  };
}

function slipFor(patch: Partial<EmployeeInput> = {}, options: { days?: MonthDay[]; settings?: Partial<EngineSettings>; treat?: boolean } = {}) {
  const days = options.days ?? month();
  const slip = calculateSlip({
    employee: employee(days, patch),
    days,
    settings: { ...SETTINGS, ...options.settings },
    treatUnmarkedAsPresent: options.treat ?? false,
  });
  if (!slip) throw new Error("no slip");
  return slip;
}

const UNPAID = { factor: 0, holiday: false };
const HALF = { factor: 0.5, holiday: false };

describe("salary engine (PRD §6.1)", () => {
  it("full month: every day present or a paid day off pays the whole monthly gross", () => {
    const slip = slipFor();
    expect(slip.basis_days).toBe(31);
    expect(slip.payable_days).toBe(31);
    expect(slip.earned_paisa).toBe(3_000_000);
    expect(slip.net_paisa).toBe(3_000_000);
    expect(slip.unmarked_days).toBe(0);
    expect(slip.gross_paisa).toBe(3_000_000);
  });

  it("half day: 30.5 of 31 days, each earning line prorated and rounded once", () => {
    const days = month();
    const slip = slipFor({ attendance: marks(days, { 3: HALF }) }, { days });
    expect(slip.payable_days).toBe(30.5);
    // 25,000 × 30.5 / 31 = 24,596.774… → 24,596.77; 5,000 × 30.5 / 31 = 4,919.354… → 4,919.35
    expect(slip.lines.map((line) => line.amount_paisa).slice(0, 2)).toEqual([2_459_677, 491_935]);
    expect(slip.earned_paisa).toBe(2_951_612);
  });

  it("unpaid leave: two Unpaid Leave days pay 29 of 31", () => {
    const days = month();
    const slip = slipFor({ attendance: marks(days, { 3: UNPAID, 4: UNPAID }) }, { days });
    expect(slip.payable_days).toBe(29);
    // 23,387.096… → 23,387.10 and 4,677.419… → 4,677.42
    expect(slip.earned_paisa).toBe(2_338_710 + 467_742);
  });

  it("bonus: a one-time earning is added in full, never prorated", () => {
    const days = month();
    const slip = slipFor(
      {
        attendance: marks(days, { 3: UNPAID }),
        adjustments: [{ id: "b1", kind: "earning", amount_paisa: 1_000_000, reason: "Dashain bonus" }],
      },
      { days },
    );
    expect(slip.onetime_earnings_paisa).toBe(1_000_000);
    expect(slip.net_paisa).toBe(slip.earned_paisa + 1_000_000);
    expect(slip.lines.some((line) => line.label === "Dashain bonus" && line.amount_paisa === 1_000_000)).toBe(true);
  });

  it("rounding: per component, not on the total (Q4 example: 29.5 of 31 days)", () => {
    const days = month();
    const slip = slipFor({ attendance: marks(days, { 3: HALF, 4: UNPAID }) }, { days });
    expect(slip.payable_days).toBe(29.5);
    // total-first would give Rs. 28,548.39; per line 23,790.32 + 4,758.06 = Rs. 28,548.38
    expect(slip.earned_paisa).toBe(2_854_838);
  });

  it("rounding: an exact half paisa rounds up", () => {
    const days = month(31);
    const odd: Structure = { ...STRUCTURE, basic_paisa: 10_001, components: [] };
    const half = Object.fromEntries(Array.from({ length: 31 }, (_, i) => [i + 1, i < 15 ? UNPAID : {}])) as Record<number, Partial<Mark>>;
    half[16] = HALF;
    // payable 15.5 of 31 → 10,001 × 0.5 = 5,000.5 paisa → 5,001
    const slip = slipFor({ structure: odd, attendance: marks(days, half).map((m) => ({ ...m, holiday: false })) }, {
      days: days.map((d) => ({ ...d, off: false })),
    });
    expect(slip.payable_days).toBe(15.5);
    expect(slip.earned_paisa).toBe(5_001);
  });

  it("percent component is a percent of basic, prorated like other earnings", () => {
    const days = month();
    const structure: Structure = { ...STRUCTURE, components: [{ name: "Dearness", kind: "earning", percent_bp: 1000 }] };
    const full = slipFor({ structure });
    expect(full.gross_paisa).toBe(2_750_000);
    expect(full.earned_paisa).toBe(2_750_000);
    const part = slipFor({ structure, attendance: marks(days, { 3: UNPAID }) }, { days });
    // 2,500 × 30 / 31 = 2,419.354… → 2,419.35
    expect(part.lines[1]?.amount_paisa).toBe(241_935);
  });

  it("fixed deductions and income tax are not prorated; nothing statutory without the flags", () => {
    const days = month();
    const structure: Structure = {
      ...STRUCTURE,
      components: [...STRUCTURE.components, { name: "Meal charge", kind: "deduction", amount_paisa: 150_000 }],
      monthly_tax_paisa: 50_000,
    };
    const slip = slipFor({ structure, attendance: marks(days, { 3: UNPAID }) }, { days });
    expect(slip.fixed_deductions_paisa).toBe(150_000);
    expect(slip.tax_paisa).toBe(50_000);
    expect(slip.employee_statutory_paisa).toBe(0);
    expect(slip.employer_statutory_paisa).toBe(0);
    expect(slip.net_paisa).toBe(slip.earned_paisa - 200_000);
  });

  it("SSF and PF: rate % of earned basic for opted-in staff; employer share only when switched on", () => {
    const days = month();
    const structure: Structure = { ...STRUCTURE, ssf_opt_in: true, pf_opt_in: true };
    const slip = slipFor({ structure, attendance: marks(days, { 3: UNPAID }) }, { days });
    // earned basic 25,000 × 30 / 31 = 24,193.55; SSF 11 % = 2,661.29 (2,661.2905); PF 10 % = 2,419.36 (2,419.355)
    expect(slip.lines[0]?.amount_paisa).toBe(2_419_355);
    expect(slip.employee_statutory_paisa).toBe(266_129 + 241_936);
    expect(slip.employer_statutory_paisa).toBe(0);
    const shared = slipFor({ structure }, { settings: { employerShare: true } });
    expect(shared.employer_statutory_paisa).toBe(500_000 + 250_000);
    expect(shared.net_paisa).toBe(3_000_000 - 275_000 - 250_000);
  });

  it("advance recovery: the instalment, capped by the balance and by the net before recovery", () => {
    const advance = { id: "a1", advance_no: "ADV-1", given_on: "2026-03-01", monthly_recovery_paisa: 200_000, balance_paisa: 300_000, paused: false };
    expect(slipFor({ advances: [advance] }).advance_recovery_paisa).toBe(200_000);
    expect(slipFor({ advances: [{ ...advance, balance_paisa: 100_000 }] }).advance_recovery_paisa).toBe(100_000);
    expect(slipFor({ advances: [{ ...advance, paused: true }] }).advance_recovery_paisa).toBe(0);
    const small: Structure = { ...STRUCTURE, basic_paisa: 150_000, components: [] };
    const capped = slipFor({ structure: small, advances: [advance] });
    expect(capped.advance_recovery_paisa).toBe(150_000);
    expect(capped.net_paisa).toBe(0);
  });

  it("advance recovery: oldest advance first, then the next one with what is left", () => {
    const result = recoverAdvances(
      [
        { id: "new", advance_no: "ADV-2", given_on: "2026-04-01", monthly_recovery_paisa: 500, balance_paisa: 500, paused: false },
        { id: "old", advance_no: "ADV-1", given_on: "2026-03-01", monthly_recovery_paisa: 700, balance_paisa: 700, paused: false },
      ],
      1_000n,
    );
    expect(result).toEqual([
      { advance_id: "old", advance_no: "ADV-1", amount_paisa: 700 },
      { advance_id: "new", advance_no: "ADV-2", amount_paisa: 300 },
    ]);
    expect(recoverAdvances([], -5n)).toEqual([]);
  });

  it("joining mid-month: days before joining are not payable; the basis stays the full month", () => {
    const days = month();
    const slip = slipFor({ joined_on: days[10]!.date });
    expect(slip.basis_days).toBe(31);
    expect(slip.payable_days).toBe(21);
  });

  it("leaving mid-month: days after the status date are not payable", () => {
    const days = month();
    const slip = slipFor({ left_on: days[19]!.date });
    expect(slip.payable_days).toBe(20);
  });

  it("unmarked working days pay nothing and are counted; 'treat as present' pays them", () => {
    const days = month();
    const attendance = marks(days).filter((_, index) => index !== 2 && index !== 3);
    const slip = slipFor({ attendance }, { days });
    expect(slip.unmarked_days).toBe(2);
    expect(slip.payable_days).toBe(29);
    const treated = slipFor({ attendance }, { days, treat: true });
    expect(treated.unmarked_days).toBe(2);
    expect(treated.payable_days).toBe(31);
  });

  it("a day off counts as paid even when not marked", () => {
    const days = month();
    const attendance = marks(days).filter((mark) => !mark.holiday);
    const slip = slipFor({ attendance }, { days });
    expect(slip.unmarked_days).toBe(0);
    expect(slip.payable_days).toBe(31);
  });

  it("working-days basis: days off are left out of the basis and add nothing", () => {
    const days = month();
    expect(basisDays(days, "working_days")).toBe(27);
    const slip = slipFor({ attendance: marks(days, { 3: UNPAID }) }, { days, settings: { basis: "working_days" } });
    expect(slip.basis_days).toBe(27);
    expect(slip.payable_days).toBe(26);
    // 25,000 × 26 / 27 = 24,074.074… → 24,074.07
    expect(slip.lines[0]?.amount_paisa).toBe(2_407_407);
  });

  it("fixed 30 basis: a 31-day month never pays above the monthly gross", () => {
    const slip = slipFor({}, { settings: { basis: "fixed_30" } });
    expect(slip.basis_days).toBe(30);
    expect(slip.payable_days).toBe(30);
    expect(slip.earned_paisa).toBe(3_000_000);
  });

  it("daily wage: rate × payable days; holidays unpaid unless the school sets it", () => {
    const days = month();
    const daily: Structure = { id: "d1", pay_basis: "daily", basic_paisa: 100_000, components: [], ssf_opt_in: false, pf_opt_in: false, monthly_tax_paisa: 0 };
    const attendance = marks(days, { 3: HALF });
    const slip = slipFor({ structure: daily, attendance }, { days });
    // 27 working days: 26 present + 1 half = 26.5; 4 holidays unpaid
    expect(slip.payable_days).toBe(26.5);
    expect(slip.earned_paisa).toBe(2_650_000);
    const paid = slipFor({ structure: daily, attendance }, { days, settings: { dailyWagePaidHolidays: true } });
    expect(paid.payable_days).toBe(30.5);
    const worked = slipFor({ structure: daily, attendance: marks(days, { 7: { factor: 1, holiday: false } }) }, { days });
    expect(worked.payable_days).toBe(28);
  });

  it("worked on a school holiday (T5.1): a daily wage is paid, a monthly salary is not counted twice", () => {
    // Day 10 is a school holiday (off, like the weekly offs 7, 14, 21, 28): 26 working days.
    const days = month().map((day, index) => (index === 9 ? { ...day, off: true } : day));
    const worked = { factor: 1, holiday: false }; // Present on the holiday ("Worked on holiday")
    const daily: Structure = { id: "d1", pay_basis: "daily", basic_paisa: 100_000, components: [], ssf_opt_in: false, pf_opt_in: false, monthly_tax_paisa: 0 };

    const dailyRested = slipFor({ structure: daily, attendance: marks(days) }, { days });
    const dailyWorked = slipFor({ structure: daily, attendance: marks(days, { 10: worked }) }, { days });
    expect(dailyRested.payable_days).toBe(26);
    expect(dailyWorked.payable_days).toBe(27);
    expect(dailyWorked.earned_paisa - dailyRested.earned_paisa).toBe(100_000);

    for (const basis of ["bs_month_days", "fixed_30", "working_days"] as const) {
      const rested = slipFor({ attendance: marks(days) }, { days, settings: { basis } });
      const workedSlip = slipFor({ attendance: marks(days, { 10: worked }) }, { days, settings: { basis } });
      expect(workedSlip.payable_days, basis).toBe(rested.payable_days);
      expect(workedSlip.earned_paisa, basis).toBe(rested.earned_paisa);
      expect(workedSlip.earned_paisa, basis).toBe(3_000_000);
    }
  });

  it("net can go below zero (verification refuses it); the slip still adds up", () => {
    const days = month();
    const structure: Structure = { ...STRUCTURE, components: [{ name: "Hostel", kind: "deduction", amount_paisa: 5_000_000 }] };
    const slip = slipFor({ structure }, { days });
    expect(slip.net_paisa).toBe(2_500_000 - 5_000_000);
    expect(slip.advance_recovery_paisa).toBe(0);
  });

  it("every slip satisfies net = earned + one-time earnings − all deductions − recovery", () => {
    const days = month();
    const slip = slipFor(
      {
        structure: { ...STRUCTURE, ssf_opt_in: true, monthly_tax_paisa: 12_345 },
        attendance: marks(days, { 2: HALF, 5: UNPAID }),
        adjustments: [
          { id: "x", kind: "earning", amount_paisa: 77_777, reason: "Overtime" },
          { id: "y", kind: "deduction", amount_paisa: 11_111, reason: "Uniform" },
        ],
        advances: [{ id: "a", advance_no: "ADV-9", given_on: "2026-01-01", monthly_recovery_paisa: 99_999, balance_paisa: 99_999, paused: false }],
      },
      { days, settings: { employerShare: true } },
    );
    expect(slip.net_paisa).toBe(
      slip.earned_paisa + slip.onetime_earnings_paisa - slip.employee_statutory_paisa - slip.tax_paisa -
        slip.fixed_deductions_paisa - slip.onetime_deductions_paisa - slip.advance_recovery_paisa,
    );
  });

  it("calculateRun leaves out employees without a structure and lists them", () => {
    const days = month();
    const run = calculateRun({
      employees: [employee(days), employee(days, { id: "e2", code: "EMP-2", structure: null })],
      days,
      settings: SETTINGS,
      treatUnmarkedAsPresent: false,
    });
    expect(run.slips).toHaveLength(1);
    expect(run.withoutStructure).toEqual([{ id: "e2", code: "EMP-2", full_name: "Ram Thapa" }]);
  });
});
