import { z } from "zod";
import type { Role } from "@/lib/roles";
import { isoDate } from "@/modules/attendance/schemas";

/**
 * T6.4 (D-136). Outpass: the warden (or Owner / Manager) requests, the Owner or Manager
 * approves or rejects, the warden marks Out and Returned. Guardian visits: the warden or
 * O / M logs them. The Accountant and a plain Teacher get 403 from the database; every role
 * reaches it because a warden may be a Teacher.
 */
export const BOARDING_USERS: readonly Role[] = ["owner", "manager", "accountant", "teacher"];

export const OUTPASS_STATUSES = [
  { value: "requested", label: "Requested" },
  { value: "approved", label: "Approved" },
  { value: "out", label: "Out" },
  { value: "overdue", label: "Out past the return date" },
  { value: "returned", label: "Returned" },
  { value: "rejected", label: "Rejected" },
  { value: "cancelled", label: "Cancelled" },
  // D-147 (A3a): approved but never Out by the return date; does not block a new outpass.
  { value: "expired", label: "Expired (not used)" },
] as const;
export type OutpassStatus = Exclude<(typeof OUTPASS_STATUSES)[number]["value"], "overdue">;
export const outpassStatusLabel = (value: string) =>
  OUTPASS_STATUSES.find((status) => status.value === value)?.label ?? value;

export type OutpassStep = "approve" | "reject" | "out" | "returned" | "cancel";

/** The steps a user may take on an outpass (the database enforces the same rules). */
export function stepsFor(status: string, canDecide: boolean): OutpassStep[] {
  switch (status) {
    case "requested":
      return canDecide ? ["approve", "reject", "cancel"] : ["cancel"];
    case "approved":
      return ["out", "cancel"];
    case "out":
      return ["returned"];
    default:
      return [];
  }
}
/** Reject and cancel need a reason (at least 3 characters). */
export const stepNeedsReason = (step: OutpassStep) => step === "reject" || step === "cancel";

export const outpassRequestSchema = z
  .object({
    hostelId: z.uuid("Choose the hostel."),
    studentId: z.uuid("Choose the student."),
    outDate: isoDate,
    returnDate: isoDate,
    reason: z.string().trim().min(3, "Give the reason (at least 3 characters).").max(200),
    pickupBy: z.string().trim().max(100).optional(),
    pickupPhone: z.string().trim().max(20).optional(),
    /** D-147 (A3c): the pick-up person is not a saved guardian; the warden confirmed. */
    confirmPickup: z.boolean().optional(),
  })
  .refine((value) => value.returnDate >= value.outDate, {
    message: "The return date is on or after the leaving date.",
    path: ["returnDate"],
  });

export const outpassStepSchema = z
  .object({
    step: z.enum(["approve", "reject", "out", "returned", "cancel"]),
    note: z.string().trim().max(200).optional(),
  })
  .refine((value) => !stepNeedsReason(value.step) || (value.note ?? "").length >= 3, {
    message: "Give the reason (at least 3 characters).",
    path: ["note"],
  });

export const boardingListSchema = z.object({
  from: isoDate.optional(),
  to: isoDate.optional(),
  hostelId: z.uuid().optional(),
  status: z
    .enum(["requested", "approved", "out", "overdue", "returned", "rejected", "cancelled", "expired"])
    .optional(),
  q: z.string().trim().max(100).optional(),
});

export const visitAddSchema = z.object({
  hostelId: z.uuid("Choose the hostel."),
  studentId: z.uuid("Choose the student."),
  visitorName: z.string().trim().min(1, "Write the visitor's name.").max(100),
  relation: z.string().trim().max(50).optional(),
  phone: z.string().trim().max(20).optional(),
  purpose: z.string().trim().max(200).optional(),
  timeIn: z.iso.datetime({ offset: true }).optional(),
  confirmUnregistered: z.boolean().optional(),
  /** D-147 (A1): made when the form opens; the same id again returns the first visit. */
  requestId: z.uuid().optional(),
});
export const visitCloseSchema = z.object({ timeOut: z.iso.datetime({ offset: true }).optional() });

export type OutpassRow = {
  id: string;
  hostel_id: string;
  hostel_name: string;
  student_id: string;
  student_no: string;
  full_name: string;
  out_date: string;
  return_date: string;
  reason: string;
  pickup_by: string | null;
  pickup_phone: string | null;
  /** D-147 (A3c): a pick-up person who is not a saved guardian (confirmed by the warden). */
  pickup_unregistered: boolean;
  status: OutpassStatus;
  decision_note: string | null;
  /** "Student left the hostel" when the stay ended while Out (D-147, A3b). */
  return_note: string | null;
  requested_by_name: string | null;
  decided_by_name: string | null;
  out_at: string | null;
  returned_at: string | null;
  returned_on: string | null;
  late: boolean;
  overdue: boolean;
  expired: boolean;
};
export type OutpassList = {
  total: number;
  can_decide: boolean;
  totals: {
    requested: number;
    approved: number;
    out: number;
    overdue: number;
    returned: number;
    late: number;
    expired: number;
  };
  rows: OutpassRow[];
};
export type VisitRow = {
  id: string;
  hostel_name: string;
  student_id: string;
  student_no: string;
  full_name: string;
  visitor_name: string;
  relation: string | null;
  phone: string | null;
  purpose: string | null;
  guardian_id: string | null;
  guardian_name: string | null;
  unregistered_confirmed: boolean;
  time_in: string;
  time_out: string | null;
  created_by_name: string | null;
};
export type VisitList = { total: number; totals: { inside: number; unregistered: number }; rows: VisitRow[] };
