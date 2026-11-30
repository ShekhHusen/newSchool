import { z } from "zod";

/** Request bodies of the salary API (FIELDS Masters §27, Entries §9-11; Field Sheet approved). */
const isoDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, "Enter a valid date.");
const paisa = z.number().int("Amounts are whole paisa.").min(0).max(100_000_000_000);
const optionalText = (max: number) => z.string().trim().max(max).optional().default("");
const reason = z.string().trim().min(3, "Give a reason (at least 3 characters).").max(300);
const bsYear = z.number().int().min(2000).max(2200);
const bsMonth = z.number().int().min(1, "Choose a month.").max(12, "Choose a month.");
const method = z.enum(["cash", "bank", "cheque", "ewallet"], { message: "Choose how it was paid." });

export const componentSchema = z
  .object({
    name: z.string().trim().min(1, "Each component needs a name.").max(60),
    kind: z.enum(["earning", "deduction"]),
    amount_paisa: paisa.min(1, "The amount must be above zero.").optional(),
    percent_bp: z.number().int().min(1).max(100_000).optional(),
  })
  .refine((value) => (value.amount_paisa === undefined) !== (value.percent_bp === undefined), {
    message: "Give an amount or a percent of basic.",
  });

export const structureSchema = z.object({
  employeeId: z.uuid("Choose an employee."),
  effectiveFrom: isoDate,
  basic_paisa: paisa.min(1, "Enter the basic salary."),
  components: z.array(componentSchema).max(20).default([]),
  ssf: z.boolean().default(false),
  pf: z.boolean().default(false),
  monthly_tax_paisa: paisa.default(0),
  note: optionalText(300),
});

export const advanceSchema = z.object({
  employeeId: z.uuid("Choose an employee."),
  date: isoDate,
  reason: optionalText(300),
  amount_paisa: paisa.min(1, "Enter the amount."),
  monthly_paisa: paisa.min(1, "Enter the monthly recovery."),
  startYear: bsYear.nullable().optional(),
  startMonth: bsMonth.nullable().optional(),
  method,
  bankAccountId: z.uuid().nullable().optional(),
  reference: optionalText(100),
  note: optionalText(300),
});

export const pauseSchema = z.object({ bsYear, bsMonth, reason });
export const reasonOnlySchema = z.object({ reason });

export const adjustmentSchema = z.object({
  employeeId: z.uuid("Choose an employee."),
  bsYear,
  bsMonth,
  kind: z.enum(["earning", "deduction"]),
  amount_paisa: paisa.min(1, "Enter the amount."),
  reason,
});

export const monthQuerySchema = z.object({
  year: z.coerce.number().int().min(2000).max(2200),
  month: z.coerce.number().int().min(1).max(12),
  q: z.string().trim().max(100).optional(),
});

export const calculateSchema = z.object({
  bsYear,
  bsMonth,
  treatUnmarkedPresent: z.boolean().default(false),
});

export const remarkSchema = z.object({ employeeId: z.uuid(), remark: z.string().trim().max(200) });
export const decideSchema = z.object({ approve: z.boolean(), note: optionalText(300) });

const payBase = {
  date: isoDate,
  reason: optionalText(300),
  method,
  bankAccountId: z.uuid().nullable().optional(),
  reference: optionalText(100),
};
export const paySchema = z.object({ ...payBase, amount_paisa: paisa.min(1, "Enter the amount.") });
export const payAllSchema = z.object(payBase);
