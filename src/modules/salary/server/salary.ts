import { resolveSettings } from "@/config/settings";
import { post } from "@/modules/money/server/money";
import {
  calculateRun,
  type EmployeeInput,
  type EngineSettings,
  type MonthDay,
  type SalaryBasis,
} from "../engine";

/** What salary_run_inputs() returns (jsonb). */
export type RunInputs = {
  read_at: string;
  bs_year: number;
  bs_month: number;
  period_start: string;
  period_end: string;
  settings: Record<string, unknown>;
  run: { id: string; status: string; treat_unmarked_present: boolean } | null;
  days: MonthDay[];
  employees: (Omit<EmployeeInput, "attendance"> & {
    attendance: { date: string; factor: number | string; holiday: boolean }[];
  })[];
};

/** Engine settings from the school's settings in force today (registry defaults apply). */
export function engineSettings(stored: Record<string, unknown>): EngineSettings {
  const settings = resolveSettings(stored);
  return {
    basis: settings.salary_basis_days as SalaryBasis,
    ssfEmployeePercent: settings.ssf_employee_percent,
    ssfEmployerPercent: settings.ssf_employer_percent,
    pfEmployeePercent: settings.pf_employee_percent,
    pfEmployerPercent: settings.pf_employer_percent,
    employerShare: settings.statutory_employer_share,
    dailyWagePaidHolidays: settings.daily_wage_paid_holidays,
  };
}

/** Engine input from the database rows (numeric pay factors arrive as text or number). */
export function toEmployeeInputs(inputs: RunInputs): EmployeeInput[] {
  return inputs.employees.map((employee) => ({
    ...employee,
    attendance: employee.attendance.map((mark) => ({ ...mark, factor: Number(mark.factor) })),
  }));
}

/**
 * Calculate (or recalculate) the draft of a BS month: read the inputs, run the pure
 * engine, store the slips. The database re-checks the slips and stores read_at as the
 * calculation time, so any later change makes the draft stale (verify refuses it).
 */
export async function calculateDraft(input: {
  actor: string;
  ip: string | null;
  bsYear: number;
  bsMonth: number;
  treatUnmarkedPresent: boolean;
}) {
  const inputs = await post<RunInputs>("salary_run_inputs", {
    p_actor: input.actor,
    p_bs_year: input.bsYear,
    p_bs_month: input.bsMonth,
  });
  const settings = engineSettings(inputs.settings);
  const result = calculateRun({
    employees: toEmployeeInputs(inputs),
    days: inputs.days,
    settings,
    treatUnmarkedAsPresent: input.treatUnmarkedPresent,
  });
  const runId = await post<string>("save_salary_draft", {
    p_actor: input.actor,
    p_bs_year: input.bsYear,
    p_bs_month: input.bsMonth,
    p_basis: settings.basis,
    p_treat_unmarked: input.treatUnmarkedPresent,
    p_inputs_read_at: inputs.read_at,
    p_slips: result.slips,
    p_ip: input.ip,
  });
  return {
    runId,
    slips: result.slips.length,
    unmarkedDays: result.slips.reduce((sum, slip) => sum + slip.unmarked_days, 0),
    withoutStructure: result.withoutStructure,
  };
}
