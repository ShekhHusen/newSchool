import { z } from "zod";
import { toPaisa } from "@/lib/money";
import type { FieldValue } from "@/modules/form-config/field-config";

export type MasterKind =
  | "bank_accounts"
  | "income_expense_heads"
  | "fee_heads"
  | "fee_structure_lines"
  | "student_fee_plan_lines"
  | "concessions";

const uuid = z.uuid("Choose from the list.");
const optionalUuid = z.union([uuid, z.literal(""), z.null()]).transform((value) => value || null);

/**
 * References of each kind (ids chosen on the screen, not Configure fields). On edit the
 * same keys may be sent to move a line; the database checks they belong to the school.
 */
export const MASTER_REFS: Record<MasterKind, z.ZodObject> = {
  bank_accounts: z.object({}),
  income_expense_heads: z.object({}),
  fee_heads: z.object({}),
  fee_structure_lines: z.object({ academic_year_id: uuid, class_id: uuid, fee_head_id: uuid }),
  student_fee_plan_lines: z.object({ student_id: uuid, fee_head_id: uuid }),
  concessions: z.object({ student_id: uuid, fee_head_id: optionalUuid.optional() }),
};

/** Rupees to paisa through the money parser (D-004). */
const paisa = (value: FieldValue) =>
  typeof value === "number" ? Number(toPaisa(value.toFixed(2))) : value === null ? null : value;

/**
 * Form values → database values: amounts in rupees become *_paisa, percent becomes basis
 * points, a month select becomes a number. Concessions keep only the value of their kind.
 */
export function toDatabaseValues(kind: MasterKind, values: Record<string, FieldValue>) {
  const out: Record<string, FieldValue> = { ...values };
  if ("amount" in out) {
    out.amount_paisa = paisa(out.amount ?? null);
    delete out.amount;
  }
  if ("percent" in out) {
    // 12.50 % → 1250 basis points, through the same exact parser as money.
    out.percent_bp =
      typeof out.percent === "number" ? Number(toPaisa(out.percent.toFixed(2))) : null;
    delete out.percent;
  }
  if ("bs_month" in out) out.bs_month = out.bs_month ? Number(out.bs_month) : null;
  if (kind === "concessions" && out.value_kind === "fixed") out.percent_bp = null;
  if (kind === "concessions" && out.value_kind === "percent") out.amount_paisa = null;
  return out;
}

/** Database row → form values (amounts back to rupee text, percent from basis points). */
export function toFormValues(row: Record<string, unknown>): Record<string, unknown> {
  const out: Record<string, unknown> = { ...row };
  if (typeof row.amount_paisa === "number") out.amount = (row.amount_paisa / 100).toFixed(2);
  if (typeof row.percent_bp === "number") out.percent = (row.percent_bp / 100).toFixed(2);
  if (typeof row.bs_month === "number") out.bs_month = String(row.bs_month);
  return out;
}

export const listQuerySchema = z.object({
  q: z.string().trim().max(100).optional(),
  academicYearId: z.uuid().optional(),
  classId: z.uuid().optional(),
  studentId: z.uuid().optional(),
  kind: z.enum(["income", "expense"]).optional(),
  active: z.enum(["1", "0"]).optional(),
});
