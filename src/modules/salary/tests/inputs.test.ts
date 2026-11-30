import { describe, expect, it, vi } from "vitest";

vi.mock("@/modules/money/server/money", () => ({ post: vi.fn() }));

import { calculateRun } from "../engine";
import { engineSettings, toEmployeeInputs, type RunInputs } from "../server/salary";

const inputs: RunInputs = {
  read_at: "2026-11-26T05:00:00Z",
  bs_year: 2083,
  bs_month: 1,
  period_start: "2026-04-14",
  period_end: "2026-04-16",
  settings: { salary_basis_days: "working_days", ssf_employee_percent: 11, statutory_employer_share: true },
  run: null,
  days: [
    { date: "2026-04-14", off: false },
    { date: "2026-04-15", off: false },
    { date: "2026-04-16", off: true },
  ],
  employees: [
    {
      id: "e1",
      code: "E1",
      full_name: "One",
      joined_on: "2020-01-01",
      left_on: null,
      structure: {
        id: "s1",
        pay_basis: "monthly",
        basic_paisa: 300_000,
        components: [],
        ssf_opt_in: true,
        pf_opt_in: false,
        monthly_tax_paisa: 0,
      },
      attendance: [
        { date: "2026-04-14", factor: "1.00", holiday: false },
        { date: "2026-04-15", factor: "0.50", holiday: false },
      ],
      adjustments: [],
      advances: [],
    },
  ],
};

describe("salary inputs from the database", () => {
  it("uses registry defaults for settings that were never saved", () => {
    expect(engineSettings({})).toEqual({
      basis: "bs_month_days",
      ssfEmployeePercent: 0,
      ssfEmployerPercent: 0,
      pfEmployeePercent: 0,
      pfEmployerPercent: 0,
      employerShare: false,
      dailyWagePaidHolidays: false,
    });
  });

  it("reads numeric pay factors sent as text and applies the stored settings", () => {
    const settings = engineSettings(inputs.settings);
    const run = calculateRun({ employees: toEmployeeInputs(inputs), days: inputs.days, settings, treatUnmarkedAsPresent: false });
    const slip = run.slips[0]!;
    // working-days basis 2; payable 1.5 → 3,000 × 1.5 / 2 = 2,250; SSF 11 % = 247.50
    expect(slip.basis_days).toBe(2);
    expect(slip.payable_days).toBe(1.5);
    expect(slip.earned_paisa).toBe(225_000);
    expect(slip.employee_statutory_paisa).toBe(24_750);
    expect(slip.employer_statutory_paisa).toBe(0);
  });
});
