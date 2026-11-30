import { mulDivRound } from "@/lib/money";

/**
 * Salary engine (PRD §6.1, D-099 answers, D-100). Pure functions: the same inputs give
 * the same slip, so tests cover every rule. Money is integer paisa (bigint inside, number
 * at the edges); every line is rounded half up once (Q4).
 *
 * Monthly pay:
 *   basis days  = calendar days of the BS month | 30 | working days (not a staff holiday
 *                 or weekly off) — the `salary_basis_days` setting (Q5)
 *   payable     = Σ pay factor of the marked days inside the employment dates (Q6)
 *                 + days off that are not marked (paid, Q5); on the working-days basis a
 *                 day off adds nothing; unmarked working days add 0 (1 when the run
 *                 treats them as present); capped at the basis days
 *   each earning line (basic, allowances, percent of basic) = full × payable ÷ basis (Q2)
 *   fixed deductions, income tax, one-time items, advance recovery: not prorated (Q2)
 *   SSF / PF (opt-in) = rate % of earned basic; employer share when switched on (Q3)
 *   recovery    = oldest advance first, min(instalment, balance), never above the net
 *                 before recovery; paused or not-yet-started advances skip (Q8)
 * Daily wage (Q7): earned = daily rate × payable days; a holiday or weekly off pays only
 * when `daily_wage_paid_holidays` is on, or when it was worked (marked other than Holiday).
 */

export type SalaryBasis = "bs_month_days" | "fixed_30" | "working_days";

export type EngineSettings = {
  basis: SalaryBasis;
  ssfEmployeePercent: number;
  ssfEmployerPercent: number;
  pfEmployeePercent: number;
  pfEmployerPercent: number;
  employerShare: boolean;
  dailyWagePaidHolidays: boolean;
};

export type Component = {
  name: string;
  kind: "earning" | "deduction";
  amount_paisa?: number;
  /** Percent of basic in basis points: 1250 = 12.50 %. */
  percent_bp?: number;
};

export type Structure = {
  id: string;
  pay_basis: "monthly" | "daily";
  basic_paisa: number;
  components: Component[];
  ssf_opt_in: boolean;
  pf_opt_in: boolean;
  monthly_tax_paisa: number;
};

export type MonthDay = { date: string; off: boolean };
export type Mark = { date: string; factor: number; holiday: boolean };
export type OneTimeItem = { id: string; kind: "earning" | "deduction"; amount_paisa: number; reason: string };
export type OpenAdvance = {
  id: string;
  advance_no: string;
  given_on: string;
  monthly_recovery_paisa: number;
  balance_paisa: number;
  paused: boolean;
};

export type EmployeeInput = {
  id: string;
  code: string;
  full_name: string;
  joined_on: string;
  left_on: string | null;
  structure: Structure | null;
  attendance: Mark[];
  adjustments: OneTimeItem[];
  /** Advances whose recovery has started by this month, with a balance, oldest first. */
  advances: OpenAdvance[];
};

export type SlipLine = {
  key: string;
  label: string;
  kind: "earning" | "deduction" | "employer";
  full_paisa: number | null;
  amount_paisa: number;
};

export type Slip = {
  employee_id: string;
  structure_id: string;
  pay_basis: "monthly" | "daily";
  basis_days: number;
  payable_days: number;
  unmarked_days: number;
  basic_paisa: number;
  gross_paisa: number;
  earned_paisa: number;
  onetime_earnings_paisa: number;
  employee_statutory_paisa: number;
  tax_paisa: number;
  employer_statutory_paisa: number;
  fixed_deductions_paisa: number;
  onetime_deductions_paisa: number;
  advance_recovery_paisa: number;
  net_paisa: number;
  lines: SlipLine[];
  recoveries: { advance_id: string; advance_no: string; amount_paisa: number }[];
};

const big = (value: number) => BigInt(Math.round(value));
const num = (value: bigint) => Number(value);
/** Pay factor (0.00-1.00) in hundredths of a day. */
const centi = (factor: number) => Math.round(factor * 100);

/** Basis days of the month for the setting (Q5). */
export function basisDays(days: readonly MonthDay[], basis: SalaryBasis): number {
  if (basis === "fixed_30") return 30;
  if (basis === "working_days") return days.filter((day) => !day.off).length;
  return days.length;
}

/** Days of the month inside the employment dates (inclusive). */
export function employedDays(days: readonly MonthDay[], joinedOn: string, leftOn: string | null) {
  return days.filter((day) => day.date >= joinedOn && (leftOn === null || day.date <= leftOn));
}

/**
 * Payable days in hundredths of a day, and unmarked working days (PRD §6.1, Q5-Q7).
 */
export function payableDays(input: {
  days: readonly MonthDay[];
  marks: readonly Mark[];
  joinedOn: string;
  leftOn: string | null;
  basis: SalaryBasis;
  daily: boolean;
  dailyWagePaidHolidays: boolean;
  treatUnmarkedAsPresent: boolean;
}): { payableCenti: number; unmarked: number } {
  const marks = new Map(input.marks.map((mark) => [mark.date, mark]));
  let payable = 0;
  let unmarked = 0;
  for (const day of employedDays(input.days, input.joinedOn, input.leftOn)) {
    const mark = marks.get(day.date);
    if (input.daily) {
      const holidayLike = mark ? mark.holiday : day.off;
      if (holidayLike) payable += input.dailyWagePaidHolidays ? 100 : 0;
      else if (mark) payable += centi(mark.factor);
      else {
        unmarked += 1;
        if (input.treatUnmarkedAsPresent) payable += 100;
      }
      continue;
    }
    if (day.off && input.basis === "working_days") continue;
    if (mark) payable += centi(mark.factor);
    else if (day.off) payable += 100;
    else {
      unmarked += 1;
      if (input.treatUnmarkedAsPresent) payable += 100;
    }
  }
  return { payableCenti: payable, unmarked };
}

/** Full monthly amount of a component (percent of basic rounded half up once). */
export function componentFull(component: Component, basic: bigint): bigint {
  if (component.amount_paisa !== undefined) return big(component.amount_paisa);
  return mulDivRound(basic, big(component.percent_bp ?? 0), 10000n);
}

/** An earning prorated by payable ÷ basis days, rounded once on the line (Q2, Q4). */
export function proratedEarning(component: Component, basic: bigint, payableCenti: number, basis: number) {
  if (basis <= 0) return 0n;
  const denominator = BigInt(basis) * 100n;
  if (component.amount_paisa !== undefined) {
    return mulDivRound(big(component.amount_paisa), BigInt(payableCenti), denominator);
  }
  return mulDivRound(basic, big(component.percent_bp ?? 0) * BigInt(payableCenti), 10000n * denominator);
}

/** Oldest advance first; each up to its instalment and balance; total up to `available` (Q8). */
export function recoverAdvances(advances: readonly OpenAdvance[], available: bigint) {
  let left = available > 0n ? available : 0n;
  const recoveries: Slip["recoveries"] = [];
  const ordered = [...advances].sort((a, b) =>
    a.given_on === b.given_on ? a.advance_no.localeCompare(b.advance_no) : a.given_on < b.given_on ? -1 : 1,
  );
  for (const advance of ordered) {
    if (advance.paused || left === 0n) continue;
    let take = big(advance.monthly_recovery_paisa);
    if (big(advance.balance_paisa) < take) take = big(advance.balance_paisa);
    if (left < take) take = left;
    if (take <= 0n) continue;
    left -= take;
    recoveries.push({ advance_id: advance.id, advance_no: advance.advance_no, amount_paisa: num(take) });
  }
  return recoveries;
}

type Totals = { earned: bigint; fixed: bigint; lines: SlipLine[]; earnedBasic: bigint };

function monthlyLines(structure: Structure, payableCenti: number, basis: number): Totals {
  const basic = big(structure.basic_paisa);
  const basicLine = { name: "Basic salary", kind: "earning" as const, amount_paisa: structure.basic_paisa };
  const earnedBasic = proratedEarning(basicLine, basic, payableCenti, basis);
  const lines: SlipLine[] = [
    { key: "basic", label: "Basic salary", kind: "earning", full_paisa: structure.basic_paisa, amount_paisa: num(earnedBasic) },
  ];
  let earned = earnedBasic;
  let fixed = 0n;
  structure.components.forEach((component, index) => {
    const full = componentFull(component, basic);
    const amount = component.kind === "earning" ? proratedEarning(component, basic, payableCenti, basis) : full;
    if (component.kind === "earning") earned += amount;
    else fixed += amount;
    lines.push({
      key: `component:${index}`,
      label: component.name,
      kind: component.kind,
      full_paisa: num(full),
      amount_paisa: num(amount),
    });
  });
  return { earned, fixed, lines, earnedBasic };
}

function dailyLines(structure: Structure, payableCenti: number): Totals {
  const earnedBasic = mulDivRound(big(structure.basic_paisa), BigInt(payableCenti), 100n);
  const lines: SlipLine[] = [
    { key: "basic", label: "Daily wage", kind: "earning", full_paisa: structure.basic_paisa, amount_paisa: num(earnedBasic) },
  ];
  let fixed = 0n;
  structure.components.forEach((component, index) => {
    const amount = componentFull(component, big(structure.basic_paisa));
    fixed += amount;
    lines.push({ key: `component:${index}`, label: component.name, kind: "deduction", full_paisa: num(amount), amount_paisa: num(amount) });
  });
  return { earned: earnedBasic, fixed, lines, earnedBasic };
}

function statutoryLines(structure: Structure, earnedBasic: bigint, settings: EngineSettings) {
  const lines: SlipLine[] = [];
  let employee = 0n;
  let employer = 0n;
  const add = (on: boolean, name: string, employeePercent: number, employerPercent: number) => {
    if (!on) return;
    const own = mulDivRound(earnedBasic, big(employeePercent), 100n);
    employee += own;
    lines.push({ key: name.toLowerCase(), label: `${name} (${employeePercent} %)`, kind: "deduction", full_paisa: null, amount_paisa: num(own) });
    if (settings.employerShare && employerPercent > 0) {
      const school = mulDivRound(earnedBasic, big(employerPercent), 100n);
      employer += school;
      lines.push({ key: `${name.toLowerCase()}_employer`, label: `${name} employer share (${employerPercent} %)`, kind: "employer", full_paisa: null, amount_paisa: num(school) });
    }
  };
  add(structure.ssf_opt_in, "SSF", settings.ssfEmployeePercent, settings.ssfEmployerPercent);
  add(structure.pf_opt_in, "PF", settings.pfEmployeePercent, settings.pfEmployerPercent);
  return { employee, employer, lines };
}

/** One employee's slip for the month, or null without a salary structure. */
export function calculateSlip(input: {
  employee: EmployeeInput;
  days: readonly MonthDay[];
  settings: EngineSettings;
  treatUnmarkedAsPresent: boolean;
}): Slip | null {
  const { employee, settings } = input;
  const structure = employee.structure;
  if (!structure) return null;
  const daily = structure.pay_basis === "daily";
  const basis = daily ? input.days.length : basisDays(input.days, settings.basis);
  const counted = payableDays({
    days: input.days,
    marks: employee.attendance,
    joinedOn: employee.joined_on,
    leftOn: employee.left_on,
    basis: settings.basis,
    daily,
    dailyWagePaidHolidays: settings.dailyWagePaidHolidays,
    treatUnmarkedAsPresent: input.treatUnmarkedAsPresent,
  });
  const payableCenti = daily ? counted.payableCenti : Math.min(counted.payableCenti, basis * 100);
  const pay = daily ? dailyLines(structure, payableCenti) : monthlyLines(structure, payableCenti, basis);
  const statutory = statutoryLines(structure, pay.earnedBasic, settings);
  const tax = big(structure.monthly_tax_paisa);
  const lines = [...pay.lines, ...statutory.lines];
  if (tax > 0n) lines.push({ key: "tax", label: "Income tax", kind: "deduction", full_paisa: null, amount_paisa: num(tax) });
  let onetimeEarnings = 0n;
  let onetimeDeductions = 0n;
  for (const item of employee.adjustments) {
    if (item.kind === "earning") onetimeEarnings += big(item.amount_paisa);
    else onetimeDeductions += big(item.amount_paisa);
    lines.push({ key: `item:${item.id}`, label: item.reason, kind: item.kind, full_paisa: null, amount_paisa: item.amount_paisa });
  }
  const beforeRecovery = pay.earned + onetimeEarnings - statutory.employee - tax - pay.fixed - onetimeDeductions;
  const recoveries = recoverAdvances(employee.advances, beforeRecovery);
  const recovery = recoveries.reduce((sum, item) => sum + big(item.amount_paisa), 0n);
  for (const item of recoveries) {
    lines.push({ key: `advance:${item.advance_id}`, label: `Advance recovery ${item.advance_no}`, kind: "deduction", full_paisa: null, amount_paisa: item.amount_paisa });
  }
  const gross = daily
    ? big(structure.basic_paisa)
    : structure.components
        .filter((component) => component.kind === "earning")
        .reduce((sum, component) => sum + componentFull(component, big(structure.basic_paisa)), big(structure.basic_paisa));
  return {
    employee_id: employee.id,
    structure_id: structure.id,
    pay_basis: structure.pay_basis,
    basis_days: basis,
    payable_days: payableCenti / 100,
    unmarked_days: counted.unmarked,
    basic_paisa: structure.basic_paisa,
    gross_paisa: num(gross),
    earned_paisa: num(pay.earned),
    onetime_earnings_paisa: num(onetimeEarnings),
    employee_statutory_paisa: num(statutory.employee),
    tax_paisa: num(tax),
    employer_statutory_paisa: num(statutory.employer),
    fixed_deductions_paisa: num(pay.fixed),
    onetime_deductions_paisa: num(onetimeDeductions),
    advance_recovery_paisa: num(recovery),
    net_paisa: num(beforeRecovery - recovery),
    lines,
    recoveries,
  };
}

/** The whole draft: slips, and employees left out because they have no structure. */
export function calculateRun(input: {
  employees: readonly EmployeeInput[];
  days: readonly MonthDay[];
  settings: EngineSettings;
  treatUnmarkedAsPresent: boolean;
}): { slips: Slip[]; withoutStructure: { id: string; code: string; full_name: string }[] } {
  const slips: Slip[] = [];
  const withoutStructure: { id: string; code: string; full_name: string }[] = [];
  for (const employee of input.employees) {
    const slip = calculateSlip({ ...input, employee });
    if (slip) slips.push(slip);
    else withoutStructure.push({ id: employee.id, code: employee.code, full_name: employee.full_name });
  }
  return { slips, withoutStructure };
}
