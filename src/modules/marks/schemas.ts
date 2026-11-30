import { z } from "zod";

/** Marks entry (T3.4, D-112). Marks are numeric(6,2), not money; Absent is its own flag. */
const twoDecimals = (value: number) =>
  Number.isFinite(value) && Math.abs(value * 100 - Math.round(value * 100)) < 1e-6;

export const markCellSchema = z
  .object({
    studentId: z.uuid(),
    component: z.enum([
      "theory",
      "practical",
      "internal",
      "discipline",
      "homework",
      "attendance",
      "handwriting",
      "presentation",
    ]),
    marks: z
      .number("Marks: enter a number.")
      .min(0, "Marks cannot be below 0.")
      .max(1000)
      .refine(twoDecimals, "Marks: at most 2 decimals.")
      .nullable(),
    absent: z.boolean().default(false),
    clientMarkedAt: z.iso.datetime().nullable().default(null),
  })
  .refine((cell) => !(cell.absent && cell.marks !== null), {
    message: "An absent student has no marks.",
    path: ["marks"],
  });

export const marksSaveSchema = z.object({
  batchId: z.uuid(),
  /** D-148: this device's id; optional so clients from before D-148 keep working. */
  deviceId: z.uuid().optional(),
  examSubjectId: z.uuid(),
  sectionId: z.uuid().nullable(),
  reason: z.string().trim().max(300).nullable().default(null),
  rows: z.array(markCellSchema).min(1, "Nothing to save.").max(2000),
});

export const sheetQuerySchema = z.object({
  examSubjectId: z.uuid(),
  sectionId: z.uuid().optional(),
});

export const sheetActionSchema = z.object({
  examSubjectId: z.uuid(),
  sectionId: z.uuid().nullable(),
});
export const unlockSchema = sheetActionSchema.extend({
  reason: z.string().trim().min(3, "Give a reason (at least 3 characters).").max(300),
});

export type SheetStatus = "open" | "submitted" | "verified";

export type Assignment = {
  exam_subject_id: string;
  exam_id: string;
  exam_name: string;
  class_name: string;
  subject_name: string;
  section_id: string | null;
  section_name: string | null;
  status: SheetStatus;
};

export type SheetComponent = { component: string; full_marks: number; pass_marks: number | null };
export type CellValue = { marks: number | null; absent: boolean };

export type SheetRow = {
  student_id: string;
  full_name: string;
  roll_no: number | null;
  marks: Record<string, CellValue>;
};

export type MarksSheet = {
  exam_subject_id: string;
  exam_id: string;
  exam_name: string;
  exam_status: string;
  class_name: string;
  subject_name: string;
  subject_code: string;
  section_id: string | null;
  section_name: string | null;
  status: SheetStatus;
  is_owner: boolean;
  is_office: boolean;
  components: SheetComponent[];
  total: number;
  empty: number;
  rows: SheetRow[];
  /**
   * Only on a sheet built from the offline pack (C3, D-121): when the pack was made, if it
   * carries the saved marks as a read-only snapshot; null when it does not.
   */
  snapshot_at?: string | null;
};

/** The text typed in one cell: "" (empty), a number, or absent. */
export type CellDraft = { text: string; absent: boolean };
export const cellKey = (studentId: string, component: string) => `${studentId}:${component}`;

/** Problem with one typed cell, or null when it may be saved. */
export function cellProblem(draft: CellDraft, fullMarks: number): string | null {
  if (draft.absent) return null;
  const text = draft.text.trim();
  if (text === "") return null;
  const value = Number(text);
  if (!Number.isFinite(value)) return "Enter a number.";
  if (value < 0) return "Cannot be below 0.";
  if (value > fullMarks) return `At most ${fullMarks}.`;
  if (!twoDecimals(value)) return "At most 2 decimals.";
  return null;
}

/** Stored value -> cell text. */
export const draftOf = (value: CellValue | undefined): CellDraft =>
  value
    ? { text: value.marks === null ? "" : String(Number(value.marks)), absent: value.absent }
    : { text: "", absent: false };

/** Typed cell -> the value sent to the server. */
export const valueOf = (draft: CellDraft): CellValue => ({
  marks: draft.absent || draft.text.trim() === "" ? null : Number(draft.text.trim()),
  absent: draft.absent,
});

export const sameValue = (a: CellValue, b: CellValue) =>
  a.absent === b.absent &&
  (a.marks === null ? b.marks === null : b.marks !== null && Number(a.marks) === Number(b.marks));

/** Sheet may be edited: exam open and sheet open, or locked but the Owner corrects. */
export function editMode(
  sheet: Pick<MarksSheet, "exam_status" | "status" | "is_owner">,
): "edit" | "correct" | "read" {
  if (sheet.exam_status !== "open") return "read";
  if (sheet.status === "open") return "edit";
  return sheet.is_owner ? "correct" : "read";
}

/** Keyboard move in the grid: Enter/Tab go down a column, at the end to the next column. */
export function nextCell(
  position: { row: number; col: number },
  size: { rows: number; cols: number },
  back: boolean,
): { row: number; col: number } | null {
  let { row, col } = position;
  if (back) {
    row -= 1;
    if (row < 0) {
      col -= 1;
      row = size.rows - 1;
    }
  } else {
    row += 1;
    if (row >= size.rows) {
      col += 1;
      row = 0;
    }
  }
  return col < 0 || col >= size.cols ? null : { row, col };
}

export const STATUS_LABEL: Record<string, { text: string; tone: "neutral" | "primary" | "alert" }> =
  {
    open: { text: "Open", tone: "neutral" },
    submitted: { text: "Submitted · locked", tone: "primary" },
    verified: { text: "Verified · locked", tone: "primary" },
  };
