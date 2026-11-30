import { z } from "zod";
import { toPaisa } from "@/lib/money";
import type { FieldValue } from "@/modules/form-config/field-config";

/** API.md: routes and stops GET staff (O, M, A), write O, M; assigning a stop O, M, A. */
export const TRANSPORT_EDITORS = ["owner", "manager"] as const;
export const TRANSPORT_ASSIGNERS = ["owner", "manager", "accountant"] as const;

const bsYear = z.number().int().min(2000).max(2200);
const bsMonth = z.number().int().min(1, "Choose the month.").max(12, "Choose the month.");

/** A student's stop from a BS fee start month (D-050). */
export const assignSchema = z.object({
  stopId: z.uuid("Choose a stop."),
  startBsYear: bsYear,
  startBsMonth: bsMonth,
});
export type AssignInput = z.infer<typeof assignSchema>;

/** End transport after this BS month (the last month billed). */
export const endSchema = z.object({ endBsYear: bsYear, endBsMonth: bsMonth });

/**
 * Transport part of the admission / edit body: an assignment, `null` to end it with the
 * current month, or absent to leave it as it is.
 */
export const studentTransportSchema = z.union([assignSchema, z.null()]).optional();

export const routeListSchema = z.object({
  q: z.string().trim().max(100).optional(),
  archived: z.enum(["1", "0"]).optional(),
});

export const routeStudentsQuerySchema = z.object({ stopId: z.uuid().optional() });

/** Stop form values (fee in rupees) → database values (fee_paisa through the money parser). */
export function stopToDatabase(values: Record<string, FieldValue>): Record<string, FieldValue> {
  const out: Record<string, FieldValue> = { ...values };
  if ("fee" in out) {
    out.fee_paisa = typeof out.fee === "number" ? Number(toPaisa(out.fee.toFixed(2))) : null;
    delete out.fee;
  }
  return out;
}

/** Stop row → form values (fee back to rupee text). */
export function stopToForm(row: Record<string, unknown>): Record<string, unknown> {
  return typeof row.fee_paisa === "number"
    ? { ...row, fee: (row.fee_paisa / 100).toFixed(2) }
    : row;
}

/** Seats note for a route: "12 of 30 seats", flagged when full or over. */
export function seatsNote(students: number, capacity: number | null) {
  if (capacity === null) return { text: `${students} students`, warn: false };
  const text = `${students} of ${capacity} seats`;
  if (students > capacity) return { text: `${text} · over by ${students - capacity}`, warn: true };
  if (students === capacity) return { text: `${text} · full`, warn: true };
  return { text, warn: false };
}

export type TransportOption = {
  id: string;
  name: string;
  vehicle_no: string | null;
  capacity: number | null;
  students_count: number;
  stops: { id: string; name: string; fee_paisa: number }[];
};

export type StudentTransport = {
  current: {
    route_id: string;
    route_name: string;
    stop_id: string;
    stop_name: string;
    start_bs_year: number;
    start_bs_month: number;
    fee_paisa: number;
    plan_amount_paisa: number | null;
  } | null;
  history: {
    route_name: string;
    stop_name: string;
    start_bs_year: number;
    start_bs_month: number;
    end_bs_year: number | null;
    end_bs_month: number | null;
    fee_paisa: number;
    status: string;
  }[];
};
