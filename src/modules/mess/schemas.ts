import { z } from "zod";
import { toPaisa } from "@/lib/money";
import type { Role } from "@/lib/roles";
import { isoDate } from "@/modules/attendance/schemas";
import type { FieldValue } from "@/modules/form-config/field-config";

/**
 * T6.3 (D-135). Mess plans and assignments: Owner and Manager write, the Accountant reads.
 * Weekly menu: Owner and Manager write, office and wardens read. Laundry: Owner and Manager
 * any hostel, a warden their own. The database checks every role and hostel again.
 */
export const MESS_EDITORS: readonly Role[] = ["owner", "manager"];
export const MESS_OFFICE: readonly Role[] = ["owner", "manager", "accountant"];
/** Every role reaches the database, which decides (a warden may be a Teacher). */
export const BOARDING_USERS: readonly Role[] = ["owner", "manager", "accountant", "teacher"];

export const MEALS = [
  { value: "breakfast", label: "Breakfast" },
  { value: "lunch", label: "Lunch" },
  { value: "snacks", label: "Snacks" },
  { value: "dinner", label: "Dinner" },
] as const;
export type Meal = (typeof MEALS)[number]["value"];
/** Sunday first, as the school week and the BS calendar screens (D-128). */
export const WEEKDAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"] as const;

const bsYear = z.number().int().min(2000).max(2200);
const bsMonth = z.number().int().min(1, "Choose the month.").max(12, "Choose the month.");

export const messAssignSchema = z.object({
  planId: z.uuid("Choose a plan."),
  startBsYear: bsYear,
  startBsMonth: bsMonth,
});
export const messStopSchema = z.object({ endBsYear: bsYear, endBsMonth: bsMonth });
export const messStudentsQuerySchema = z.object({
  planId: z.uuid().optional(),
  q: z.string().trim().max(100).optional(),
});

export const menuSchema = z.object({
  rows: z
    .array(
      z.object({
        weekday: z.number().int().min(0).max(6),
        meal: z.enum(["breakfast", "lunch", "snacks", "dinner"]),
        items: z.string().trim().max(300, "At most 300 characters."),
      }),
    )
    .max(28),
});

export const laundryAddSchema = z.object({
  hostelId: z.uuid("Choose the hostel."),
  studentId: z.uuid("Choose the student."),
  givenOn: isoDate,
  items: z.number().int().min(1, "At least 1 item.").max(100),
  note: z.string().trim().max(200).optional(),
  /** D-147 (A1): made when the form opens; the same id again returns the first entry. */
  requestId: z.uuid().optional(),
});
export const laundryCloseSchema = z.discriminatedUnion("action", [
  z.object({
    action: z.literal("return"),
    returnedOn: isoDate,
    count: z.number().int().min(0).max(100),
    issue: z.string().trim().max(200).optional(),
  }),
  z.object({
    action: z.literal("cancel"),
    reason: z.string().trim().min(3, "Give a reason (at least 3 characters).").max(200),
  }),
]);
export const laundryListSchema = z.object({
  from: isoDate.optional(),
  to: isoDate.optional(),
  hostelId: z.uuid().optional(),
  status: z.enum(["given", "returned", "cancelled"]).optional(),
  q: z.string().trim().max(100).optional(),
});
export const laundryOptionsSchema = z.object({
  hostelId: z.uuid(),
  q: z.string().trim().max(100).optional(),
});

/** Plan form (rupees) → database (paisa); row → form. */
export function planToDatabase(values: Record<string, FieldValue>): Record<string, FieldValue> {
  const out: Record<string, FieldValue> = { ...values };
  if ("monthly_fee" in out) {
    out.monthly_fee_paisa =
      typeof out.monthly_fee === "number" ? Number(toPaisa(out.monthly_fee.toFixed(2))) : null;
    delete out.monthly_fee;
  }
  return out;
}
export function planToForm(row: Record<string, unknown>): Record<string, unknown> {
  return typeof row.monthly_fee_paisa === "number"
    ? { ...row, monthly_fee: (row.monthly_fee_paisa / 100).toFixed(2) }
    : row;
}

/** Menu text of one cell, "" when the meal is not set. */
export function menuCell(
  rows: readonly { weekday: number; meal: string; items: string }[],
  weekday: number,
  meal: string,
): string {
  return rows.find((row) => row.weekday === weekday && row.meal === meal)?.items ?? "";
}

/** Cells that differ from what was loaded (an emptied cell is sent as "" = remove). */
export function changedMenu(
  before: readonly { weekday: number; meal: string; items: string }[],
  after: readonly { weekday: number; meal: string; items: string }[],
) {
  return after.filter(
    (cell) => menuCell(before, cell.weekday, cell.meal) !== cell.items.trim(),
  );
}

export type MessStudent = {
  student_id: string;
  student_no: string;
  full_name: string;
  residence_type: string | null;
  class_name: string | null;
  section_name: string | null;
  plan_id: string;
  plan_name: string;
  start_bs_year: number;
  start_bs_month: number;
  fee_paisa: number;
  plan_amount_paisa: number | null;
};
export type MessStay = {
  id: string;
  status: "active" | "ended";
  plan_id: string;
  plan_name: string;
  start_bs_year: number;
  start_bs_month: number;
  end_bs_year: number | null;
  end_bs_month: number | null;
  end_reason: "changed" | "stopped" | "left" | null;
  fee_paisa: number;
};
export type LaundryRow = {
  id: string;
  hostel_id: string;
  hostel_name: string;
  student_id: string;
  student_no: string;
  full_name: string;
  given_on: string;
  items_count: number;
  note: string | null;
  status: "given" | "returned" | "cancelled";
  returned_on: string | null;
  returned_count: number | null;
  issue: string | null;
  cancel_reason: string | null;
  created_by_name: string | null;
};
export type LaundryList = {
  total: number;
  totals: { given: number; returned: number; items_out: number; with_issue: number };
  rows: LaundryRow[];
};
