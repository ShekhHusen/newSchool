import { z } from "zod";
import type { Role } from "@/lib/roles";
import { isoDate } from "@/modules/attendance/schemas";

/**
 * T6.5 (D-137): health room records are for the Owner, the Manager and the users the Owner
 * names as health room staff (any role). Every role reaches the database, which checks and
 * logs every read; the Owner alone names the staff.
 */
export const HEALTH_USERS: readonly Role[] = ["owner", "manager", "accountant", "teacher"];
export const HEALTH_STAFF_ADMINS: readonly Role[] = ["owner"];

export const OUTCOMES = [
  { value: "back_to_class", label: "Back to class" },
  { value: "rest", label: "Rest in the health room" },
  { value: "sent_home", label: "Sent home" },
  { value: "hospital", label: "Sent to hospital" },
] as const;
export type Outcome = (typeof OUTCOMES)[number]["value"];
export const outcomeLabel = (value: string) => OUTCOMES.find((item) => item.value === value)?.label ?? value;

const text = (max: number) => z.string().trim().max(max).optional();

export const visitCreateSchema = z.object({
  studentId: z.uuid("Choose the student."),
  visitAt: z.iso.datetime({ offset: true }).optional(),
  complaint: z.string().trim().min(2, "Write the complaint.").max(300),
  temperatureC: z.number().min(30).max(45).nullable().optional(),
  treatment: text(500),
  outcome: z.enum(["back_to_class", "rest", "sent_home", "hospital"], { message: "Choose the outcome." }),
  followUp: text(300),
  /** D-147 (A4): only with the outcome rest; the visit day to 14 days after it (checked in the database). */
  restUntil: isoDate.nullable().optional(),
  /** D-147 (A1): made when the form opens; the same id again returns the first visit. */
  requestId: z.uuid().optional(),
});
export const visitUpdateSchema = visitCreateSchema.omit({ studentId: true, requestId: true }).partial();

/** The longest rest in the health room after the visit day (D-147). */
export const REST_MAX_DAYS = 14;

/** An AD date plus some days (YYYY-MM-DD, calendar days, no time zone shift). */
export function addDaysAd(ad: string, days: number): string {
  const date = new Date(`${ad}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() + days);
  return date.toISOString().slice(0, 10);
}

/** The last day of rest of a recorded "rest" visit, or null. */
export const restsUntil = (visit: { outcome: string; rest_until?: string | null }) =>
  visit.outcome === "rest" && visit.rest_until ? visit.rest_until : null;
export const voidSchema = z.object({
  reason: z.string().trim().min(3, "Give the reason (at least 3 characters).").max(200),
});
export const staffAddSchema = z.object({ userId: z.uuid("Choose the user.") });
export const healthListSchema = z.object({
  from: isoDate.optional(),
  to: isoDate.optional(),
  outcome: z.enum(["back_to_class", "rest", "sent_home", "hospital"]).optional(),
  voided: z.enum(["1", "0"]).optional(),
  q: z.string().trim().max(100).optional(),
});

/** API body → the database's field names (only the fields sent). */
export function visitValues(body: z.infer<typeof visitUpdateSchema>): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  if (body.visitAt !== undefined) out.visit_at = body.visitAt;
  if (body.complaint !== undefined) out.complaint = body.complaint;
  if (body.temperatureC !== undefined) out.temperature_c = body.temperatureC;
  if (body.treatment !== undefined) out.treatment = body.treatment;
  if (body.outcome !== undefined) out.outcome = body.outcome;
  if (body.followUp !== undefined) out.follow_up = body.followUp;
  if (body.restUntil !== undefined) out.rest_until = body.restUntil;
  return out;
}

export type HealthVisit = {
  id: string;
  student_id: string;
  student_no: string;
  full_name: string;
  class_name: string | null;
  section_name: string | null;
  residence_type: string | null;
  visit_at: string;
  complaint: string;
  temperature_c: number | null;
  treatment: string | null;
  outcome: Outcome;
  follow_up: string | null;
  /** D-147 (A4): last night of rest in the health room (Sick on the night roll call). */
  rest_until: string | null;
  status: "recorded" | "voided";
  void_reason: string | null;
  created_by_name: string | null;
};
export type HealthList = {
  total: number;
  totals: { rest: number; sent_home: number; hospital: number; students: number };
  rows: HealthVisit[];
};
export type StudentHealth = {
  student: {
    id: string;
    full_name: string;
    student_no: string;
    blood_group: string | null;
    medical_notes: string | null;
    emergency_contact_name: string | null;
    emergency_contact_phone: string | null;
    emergency_contact_relation: string | null;
  };
  visits: Pick<
    HealthVisit,
    | "id"
    | "visit_at"
    | "complaint"
    | "temperature_c"
    | "treatment"
    | "outcome"
    | "follow_up"
    | "rest_until"
    | "status"
    | "void_reason"
  >[];
};
