import { z } from "zod";
import { toPaisa } from "@/lib/money";

const isoDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, "Enter a valid date.");

export const INACTIVE_REASONS = [
  { value: "left", label: "Left" },
  { value: "tc_issued", label: "TC issued" },
  { value: "passed_out", label: "Passed out" },
] as const;

/** FIELDS §20: reason, date, optional TC number and note. */
export const deactivateSchema = z.object({
  reason: z.enum(["left", "tc_issued", "passed_out"], { message: "Choose a reason." }),
  date: isoDate,
  note: z.string().trim().max(300).default(""),
  tcNo: z.string().trim().max(30).default(""),
});

/** FIELDS §21: same student and number; date, class, section, roll number, reason. */
export const readmitSchema = z.object({
  date: isoDate,
  classId: z.uuid("Choose a class."),
  sectionId: z.uuid().nullable().default(null),
  rollNo: z.number().int().min(1).max(9999).nullable().default(null),
  reason: z.string().trim().min(3, "Give a reason (at least 3 characters).").max(300),
});

export const listQuerySchema = z.object({
  q: z.string().trim().max(100).optional(),
  classId: z.uuid().optional(),
  sectionId: z.uuid().optional(),
  status: z.enum(["active", "inactive", "all"]).default("active"),
});

export const siblingSchema = z.object({ siblingId: z.uuid("Choose a student.") });

export const guardianIdSchema = z.union([z.uuid(), z.literal(""), z.null()]).optional();

export type StudentListRow = {
  id: string;
  student_no: string;
  full_name: string;
  class_id: string;
  class_name: string;
  section_id: string | null;
  section_name: string | null;
  roll_no: number | null;
  gender: string | null;
  status: "active" | "inactive";
  status_reason: string | null;
  status_date: string | null;
  joined_on: string;
  family_id: string | null;
  tc_no: string | null;
  guardian_name: string | null;
  guardian_phone: string | null;
};

export type StudentGuardian = Record<string, string | number | boolean | null> & {
  id: string;
  relation: string;
  full_name: string;
};

export type StudentDetail = Record<string, unknown> & {
  id: string;
  student_no: string;
  full_name: string;
  class_name: string;
  section_name: string | null;
  status: "active" | "inactive";
  guardians: StudentGuardian[];
  history: {
    event: string;
    status: string;
    reason: string | null;
    note: string | null;
    event_date: string;
    class_name: string | null;
    section_name: string | null;
    roll_no: number | null;
    tc_no: string | null;
  }[];
  siblings: {
    id: string;
    student_no: string;
    full_name: string;
    class_name: string;
    status: string;
  }[];
  family_label: string | null;
  photoUrl?: string | null;
};

/** Readable only by the Owner and the Manager (SECURITY §5); the database enforces it. */
export const PRIVATE_STUDENT_FIELDS: readonly string[] = [
  "birth_certificate_no",
  "iemis_code",
  "blood_group",
  "medical_notes",
  "emergency_contact_name",
  "emergency_contact_phone",
  "emergency_contact_relation",
];

/** Keys every reader keeps besides the visible Configure fields. */
export const ALWAYS_KEEP = [
  "id",
  "student_no",
  "full_name",
  "class_id",
  "class_name",
  "section_id",
  "section_name",
  "roll_no",
  "status",
  "status_reason",
  "status_note",
  "status_date",
  "tc_no",
  "family_id",
  "family_label",
  "guardians",
  "history",
  "siblings",
  "photoUrl",
  "guardian_name",
  "guardian_phone",
  "joined_on",
  "gender",
];

/** Rupees (validated to 2 decimals) → integer paisa through the money parser (D-004). */
export function rupeesToPaisa(value: number | string): number {
  const text = typeof value === "number" ? value.toFixed(2) : value;
  return Number(toPaisa(text));
}

export function paisaToRupees(paisa: number | null | undefined): string {
  if (paisa === null || paisa === undefined) return "";
  const sign = paisa < 0 ? "-" : "";
  const abs = Math.abs(paisa);
  return `${sign}${Math.floor(abs / 100)}.${String(abs % 100).padStart(2, "0")}`;
}
