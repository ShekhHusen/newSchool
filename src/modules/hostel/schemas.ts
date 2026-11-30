import { z } from "zod";
import { toPaisa } from "@/lib/money";
import type { Role } from "@/lib/roles";
import { isoDate } from "@/modules/attendance/schemas";
import type { FieldValue } from "@/modules/form-config/field-config";

/**
 * T6.1 (D-133). Owner and Manager set up hostels and allocate beds; the Accountant reads
 * (fee and allocation); a warden (any role) reads only their own hostel; a Teacher who is
 * not a warden gets nothing. Routes let every signed-in role through to the database, which
 * checks the role or the warden's hostel (42501 → 403, other hostel → 404).
 */
export const HOSTEL_EDITORS: readonly Role[] = ["owner", "manager"];
export const HOSTEL_READERS: readonly Role[] = ["owner", "manager", "accountant", "teacher"];

export const HOSTEL_TYPES = [
  { value: "boys", label: "Boys" },
  { value: "girls", label: "Girls" },
  { value: "mixed", label: "Mixed" },
] as const;
export type HostelType = (typeof HOSTEL_TYPES)[number]["value"];

export const hostelTypeLabel = (value: string) =>
  HOSTEL_TYPES.find((type) => type.value === value)?.label ?? value;

const bsYear = z.number().int().min(2000).max(2200);
const bsMonth = z.number().int().min(1, "Choose the month.").max(12, "Choose the month.");

/** Allocate a bed or move to another bed. */
export const allocateSchema = z.object({
  bedId: z.uuid("Choose a bed."),
  startDate: isoDate,
  feeBsYear: bsYear,
  feeBsMonth: bsMonth,
  /** The Owner / Manager confirmed the boys / girls hostel warning. */
  confirmGender: z.boolean().optional(),
});
export type AllocateInput = z.infer<typeof allocateSchema>;

export const vacateSchema = z.object({ endDate: isoDate });

export const wardenSchema = z
  .object({ employeeId: z.uuid().optional(), userId: z.uuid().optional() })
  .refine((value) => Boolean(value.employeeId) !== Boolean(value.userId), {
    message: "Choose one employee.",
    path: ["employeeId"],
  });

export const archiveSchema = z.object({ active: z.boolean() });
export const bedAddSchema = z.object({ bedNo: z.string().trim().max(10).optional() });

export const hostelListSchema = z.object({
  q: z.string().trim().max(100).optional(),
  archived: z.enum(["1", "0"]).optional(),
});

export const occupancyQuerySchema = z.object({
  hostelId: z.uuid().optional(),
  floor: z.coerce.number().int().min(-5).max(50).optional(),
  vacant: z.enum(["1", "0"]).optional(),
  q: z.string().trim().max(100).optional(),
  /** "1": answer async-select options of vacant beds (allocation picker). */
  options: z.enum(["1"]).optional(),
});

/** Form value (rupees) → paisa, or null when empty (room: use the hostel fee). */
function rupeesToPaisa(value: FieldValue | undefined): number | null {
  return typeof value === "number" ? Number(toPaisa(value.toFixed(2))) : null;
}

/** Hostel form values → database values (monthly fee in paisa). */
export function hostelToDatabase(values: Record<string, FieldValue>): Record<string, FieldValue> {
  const out: Record<string, FieldValue> = { ...values };
  if ("monthly_fee" in out) {
    out.monthly_fee_paisa = rupeesToPaisa(out.monthly_fee);
    delete out.monthly_fee;
  }
  return out;
}

/** Room form values → database values (optional fee override in paisa). */
export function roomToDatabase(values: Record<string, FieldValue>): Record<string, FieldValue> {
  const out: Record<string, FieldValue> = { ...values };
  if ("fee" in out) {
    out.fee_paisa = rupeesToPaisa(out.fee);
    delete out.fee;
  }
  return out;
}

const rupeeText = (paisa: unknown) => (typeof paisa === "number" ? (paisa / 100).toFixed(2) : paisa);

/** Hostel row → form values (fee back to rupee text). */
export function hostelToForm(row: Record<string, unknown>): Record<string, unknown> {
  return { ...row, monthly_fee: rupeeText(row.monthly_fee_paisa) };
}

/** Room row → form values. */
export function roomToForm(row: Record<string, unknown>): Record<string, unknown> {
  return { ...row, fee: row.fee_paisa == null ? null : rupeeText(row.fee_paisa) };
}

/** "3 of 4 beds" / "5 of 4 · over by 1": warn when a room or hostel is full or over. */
export function capacityNote(students: number, capacity: number) {
  const text = `${students} of ${capacity}`;
  if (students > capacity) return { text: `${text} · over by ${students - capacity}`, warn: true };
  if (students === capacity) return { text: `${text} · full`, warn: true };
  return { text, warn: false };
}

/** Is a student of this gender a mismatch for this hostel type? (warning, never a block) */
export function genderMismatch(type: string, gender: string | null | undefined): boolean {
  if (!gender) return false;
  if (type === "boys") return gender !== "male";
  if (type === "girls") return gender !== "female";
  return false;
}

export type OccupancyRow = {
  hostel_id: string;
  hostel_name: string;
  hostel_type: HostelType;
  room_id: string;
  room_no: string;
  floor: number;
  capacity: number;
  room_type: string | null;
  bed_id: string;
  bed_no: string;
  student_id: string | null;
  student_name: string | null;
  student_no: string | null;
  gender: string | null;
  class_name: string | null;
  section_name: string | null;
  start_date: string | null;
  fee_paisa: number | null;
  room_students: number;
};
export type Occupancy = { total: number; occupied: number; vacant: number; rows: OccupancyRow[] };

/** Label of a bed in pickers and lists. */
export function bedLabel(row: Pick<OccupancyRow, "hostel_name" | "room_no" | "bed_no" | "floor">) {
  return `${row.hostel_name} · Room ${row.room_no} · Bed ${row.bed_no} (${floorLabel(row.floor)})`;
}

export function floorLabel(floor: number): string {
  if (floor === 0) return "Ground floor";
  if (floor < 0) return `Basement ${-floor}`;
  return `Floor ${floor}`;
}

export type StayRow = {
  id: string;
  status: "active" | "ended";
  hostel_id: string;
  hostel_name: string;
  room_no: string;
  floor: number;
  bed_no: string;
  start_date: string;
  end_date: string | null;
  end_reason: "moved" | "vacated" | "left" | null;
  fee_from_bs_year: number;
  fee_from_bs_month: number;
  fee_paisa: number | null;
};
export type StudentHostel = {
  student: {
    id: string;
    full_name: string;
    student_no: string;
    gender: string | null;
    residence_type: string | null;
    status: string;
  };
  history: StayRow[];
};

export type AllocateResult = {
  id: string;
  unchanged: boolean;
  moved?: boolean;
  fee_paisa?: number;
  fee_from_bs_year?: number;
  fee_from_bs_month?: number;
  fee_moved?: boolean;
  room_students?: number;
  capacity?: number;
  over_capacity?: boolean;
  gender_warning?: boolean;
};

/* ------------------------------------------------------------------------------------------
 * T6.2 Night roll call (D-134). Owner and Manager mark any hostel, a warden their own (last 7
 * nights); the Accountant and a plain Teacher get 403 from the database.
 * ---------------------------------------------------------------------------------------- */
export const NIGHT_STATUSES = [
  { value: "present", label: "Present", short: "P" },
  { value: "absent", label: "Absent", short: "A" },
  { value: "on_leave", label: "On leave", short: "L" },
  { value: "sick", label: "Sick", short: "S" },
] as const;
export type NightStatus = (typeof NIGHT_STATUSES)[number]["value"];
export const nightStatusLabel = (value: string | null | undefined) =>
  NIGHT_STATUSES.find((status) => status.value === value)?.label ?? "";

export const nightSheetQuerySchema = z.object({ hostelId: z.uuid(), date: isoDate });
export const nightDateQuerySchema = z.object({
  date: isoDate,
  missing: z.enum(["1", "0"]).optional(),
});

export const nightMarksSchema = z.object({
  batchId: z.uuid().optional(),
  /** D-148: this device's id; optional so clients from before D-148 keep working. */
  deviceId: z.uuid().optional(),
  hostelId: z.uuid("Choose the hostel."),
  date: isoDate,
  rows: z
    .array(
      z.object({
        studentId: z.uuid(),
        status: z.enum(["present", "absent", "on_leave", "sick"], {
          message: "Choose Present, Absent, On leave or Sick.",
        }),
        remark: z.string().trim().max(200).nullable().optional(),
        clientMarkedAt: z.iso.datetime({ offset: true }).optional(),
      }),
    )
    .min(1, "Mark at least one student.")
    .max(500),
});

export type NightRow = {
  student_id: string;
  student_no: string;
  full_name: string;
  class_name: string | null;
  section_name: string | null;
  room_no: string;
  floor: number;
  bed_no: string;
  status: NightStatus | null;
  remark: string | null;
  marked_at: string | null;
  marked_by_name: string | null;
  /** T6.4: the outpass covering this night (the screen pre-fills On leave). */
  outpass?: { id: string; reason: string; return_date: string } | null;
  /** T6.5: resting in the health room that day (no medical detail); pre-fills Sick. */
  health_rest?: boolean;
};
export type NightSheet = {
  hostel_id: string;
  hostel_name: string;
  hostel_type: HostelType;
  date: string;
  can_edit: boolean;
  holiday: string | null;
  rows: NightRow[];
};
export type NightCall = {
  hostel_id: string;
  hostel_name: string;
  students: number;
  marked: number;
  missing: number;
  present: number;
  absent: number;
  on_leave: number;
  sick: number;
  last_marked_at: string | null;
};
export type NightCalls = { date: string; hostels: number; missing: number; rows: NightCall[] };
export type NightAbsent = {
  total: number;
  absent: number;
  sick: number;
  rows: {
    student_id: string;
    student_no: string;
    full_name: string;
    class_name: string | null;
    section_name: string | null;
    hostel_name: string;
    status: "absent" | "sick";
    remark: string | null;
    marked_by_name: string | null;
  }[];
};
/**
 * T6.4 (D-136): rows not marked yet whose night is covered by an outpass get "On leave" and
 * the outpass reason as the remark; T6.5 (D-137): a student resting in the health room that
 * day gets "Sick" with "Health room". Only the screen changes; the warden still saves.
 */
export function prefillOutpass<T extends { id: string; typeId: string | null; remark: string | null }>(
  rows: readonly T[],
  sheet: Pick<NightSheet, "rows">,
): T[] {
  const byId = new Map(sheet.rows.map((row) => [row.student_id, row]));
  return rows.map((row) => {
    const source = byId.get(row.id);
    if (row.typeId || !source) return row;
    if (source.outpass) {
      return { ...row, typeId: "on_leave", remark: `Outpass: ${source.outpass.reason}`.slice(0, 200) };
    }
    // T6.5: resting in the health room; the warden sees no medical detail.
    return source.health_rest ? { ...row, typeId: "sick", remark: "Health room" } : row;
  });
}

export type NightSummary = { date: string; hostels: number; missing: number; absent: number; sick: number };
