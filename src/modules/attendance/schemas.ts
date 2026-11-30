import { z } from "zod";

export const uuidSchema = z.string().uuid();
const isoDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, "Use a date.");

export const attendanceTypeListSchema = z.object({
  for: z.enum(["student", "employee"]).optional(),
});

/** One attendance type row (public.attendance_types). */
export type AttendanceType = {
  id: string;
  code: string;
  name: string;
  applies_to: "student" | "employee" | "both";
  paid_fraction: number;
  is_leave: boolean;
  is_active: boolean;
  is_system: boolean;
  short_code: string | null;
  display_order: number;
};

/** Code shown on registers: the optional short code, else the code. */
export const registerCode = (type: Pick<AttendanceType, "code" | "short_code">) =>
  type.short_code ?? type.code;

export { isoDate };

export const sheetQuerySchema = z.object({ sectionId: uuidSchema, date: isoDate });

const remark = z.string().trim().max(200).optional().nullable();
/** When the user pressed Save on the device (offline sync, D-101). */
const clientMarkedAt = z.iso.datetime({ offset: true }).optional();

/**
 * PUT /attendance/students: one section and day, every row a student and a type.
 * batchId makes the save safe to repeat (the server dedupes it, T2.2b).
 */
export const studentMarksSchema = z.object({
  sectionId: uuidSchema,
  date: isoDate,
  batchId: uuidSchema.optional(),
  /** D-148: this device's id; optional so clients from before D-148 keep working. */
  deviceId: uuidSchema.optional(),
  rows: z
    .array(z.object({ studentId: uuidSchema, typeId: uuidSchema, remark, clientMarkedAt }))
    .min(1)
    .max(300),
});
export type StudentMarks = z.infer<typeof studentMarksSchema>;

/** PUT /attendance/employees: one day, the rows of the page being saved. */
export const employeeMarksSchema = z.object({
  date: isoDate,
  batchId: uuidSchema.optional(),
  rows: z
    .array(z.object({ employeeId: uuidSchema, typeId: uuidSchema, remark, clientMarkedAt }))
    .min(1)
    .max(100),
});
export type EmployeeMarks = z.infer<typeof employeeMarksSchema>;

/** A row the server kept because someone changed it after the device marked it. */
export type SyncConflict = {
  id: string;
  type_id: string;
  remark: string | null;
  marked_at: string;
  marked_by_name: string | null;
  /** Marks queue only: the component that someone else changed. */
  component?: string;
  /**
   * D-148: "other_device" = the same user saved a newer mark on another device (then
   * client_marked_at is that device's time); "other_user" = someone else changed it.
   * Absent on answers from before D-148.
   */
  reason?: "other_device" | "other_user";
  client_marked_at?: string | null;
};

/** Answer of both attendance PUTs (API.md §1 Offline sync). */
export type SyncResult = {
  applied: number;
  skipped: number;
  conflicts: SyncConflict[];
  duplicate?: boolean;
};

/** GET /me/offline-pack: the user's own classes for marking offline (no money data). */
export type OfflinePack = {
  user_id: string;
  today: string;
  generated_at: string;
  types: Pick<
    AttendanceType,
    "id" | "code" | "name" | "short_code" | "is_leave" | "display_order"
  >[];
  sections: {
    section_id: string;
    class_id: string;
    class_name: string;
    section_name: string;
    students: { id: string; roll_no: number | null; full_name: string }[];
  }[];
  /** Subject teacher's open exam subjects for marks entry offline (D-112). */
  marks?: OfflineMarksSheet[];
  /** Confirmed student holidays from today for 14 days (T5.4); older packs have none. */
  holidays?: { start_date: string; end_date: string; title: string }[];
  /** T6.2: a warden's hostels with today's roster (ids, names, room, bed only). */
  hostels?: {
    hostel_id: string;
    hostel_name: string;
    students: { id: string; full_name: string; room_no: string; bed_no: string }[];
  }[];
};

export type OfflineMarksSheet = {
  exam_subject_id: string;
  exam_id: string;
  exam_name: string;
  class_name: string;
  subject_name: string;
  components: { component: string; full_marks: number | string }[];
  /** True when each student carries the marks saved on the server (C3, D-121). */
  marks_snapshot?: boolean;
  sections: {
    section_id: string | null;
    section_name: string | null;
    status: string;
    students: {
      id: string;
      roll_no: number | null;
      full_name: string;
      /** Saved marks per component when the pack was made (read-only offline). */
      marks?: Record<string, { marks: number | string | null; absent: boolean }>;
    }[];
  }[];
};

/** True when any row carries a remark (refused when the remark field is switched off). */
export const hasRemark = (rows: readonly { remark?: string | null }[]) =>
  rows.some((row) => Boolean(row.remark && row.remark.trim()));

export type SheetRow = {
  student_id: string;
  student_no: string;
  roll_no: number | null;
  full_name: string;
  type_id: string | null;
  remark: string | null;
  source: "manual" | "leave" | "holiday" | null;
};

export type StudentSheet = {
  section_id: string;
  class_id: string;
  date: string;
  can_edit: boolean;
  day_off: string | null;
  /** Title of a confirmed school holiday for students on this day (T5.1): no marking. */
  holiday?: string | null;
  rows: SheetRow[];
};

export type AttendanceSection = {
  section_id: string;
  class_id: string;
  class_name: string;
  section_name: string;
  is_class_teacher: boolean;
};

/** POST /leave (FIELDS Entries §18). employeeId empty = the caller's own employee. */
export const leaveApplySchema = z
  .object({
    applicantKind: z.enum(["student", "employee"]),
    studentId: uuidSchema.optional(),
    employeeId: uuidSchema.optional(),
    typeId: uuidSchema.optional(),
    fromDate: isoDate,
    toDate: isoDate,
    reason: z.string().trim().min(1, "Write the reason.").max(500),
    halfDay: z.boolean().optional(),
  })
  .refine((value) => value.toDate >= value.fromDate, {
    path: ["toDate"],
    message: "The end date is before the start date.",
  })
  .refine((value) => value.applicantKind !== "student" || Boolean(value.studentId), {
    path: ["studentId"],
    message: "Choose the student.",
  });
export type LeaveApply = z.infer<typeof leaveApplySchema>;

export const leaveDecideSchema = z.object({
  approve: z.boolean(),
  note: z.string().trim().max(300).optional(),
});

export const leaveListSchema = z.object({
  from: isoDate,
  to: isoDate,
  status: z.enum(["pending", "approved", "rejected"]).optional(),
});

/** Database payload of leave_apply (snake case; empty keys left out). */
export function leaveValues(input: LeaveApply): Record<string, string | boolean> {
  const values: Record<string, string | boolean> = {
    applicant_kind: input.applicantKind,
    from_date: input.fromDate,
    to_date: input.toDate,
    reason: input.reason,
  };
  if (input.applicantKind === "student" && input.studentId) values.student_id = input.studentId;
  if (input.applicantKind === "employee" && input.employeeId) values.employee_id = input.employeeId;
  if (input.typeId) values.type_id = input.typeId;
  if (input.halfDay) values.half_day = true;
  return values;
}
