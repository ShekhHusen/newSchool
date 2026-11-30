import { z } from "zod";
import type { StudentResult, SubjectResult } from "./schemas";

/** Marksheet data exactly as marksheet_print() returns it (D-114). Display only. */
export type MarksheetSubject = SubjectResult & { remark: string | null };
export type MarksheetStudent = Omit<StudentResult, "subjects" | "rank"> & {
  rank: number | null;
  symbol_no: string | null;
  date_of_birth: string | null;
  attendance: {
    working_days: number;
    present_days: number;
    absent_days: number;
    percentage: number | string | null;
  } | null;
  subjects: MarksheetSubject[];
};

export type MarksheetBatch = {
  school: {
    name: string;
    address: string | null;
    phone: string | null;
    registration_no: string | null;
    school_code: string | null;
    principal_name: string | null;
    principal_designation: string | null;
  };
  publication: {
    id: string;
    kind: "exam" | "year";
    mode: string;
    published_at: string;
    exams: { exam_id: string; name: string; weightage: number | string | null }[];
  };
  exam: {
    name: string;
    kind: string;
    terminal_no: number | null;
    start_date: string;
    end_date: string;
  } | null;
  year_label: string;
  class_name: string;
  settings: {
    result_display: "percentage" | "grade" | "both";
    attendance_box: "automatic" | "entered" | "hidden";
    show_rank: boolean;
    show_symbol: boolean;
  };
  bands: {
    min_percent: number;
    max_percent: number;
    grade: string;
    grade_point: number;
    division: string;
    remark: string | null;
  }[];
  issued_on: string;
  total: number;
  offset: number;
  limit: number;
  students: MarksheetStudent[];
};

export const MARKSHEET_CHUNK = 25;

export const marksheetQuerySchema = z.object({
  sectionId: z.uuid().optional(),
  studentId: z.uuid().optional(),
  chunk: z.coerce.number().int().min(0).max(1000).default(0),
});

/**
 * Component columns of a printout: Theory and Practical always (the school's sample),
 * then any other component that a printed subject actually has, in print order.
 */
export function componentColumns(
  students: readonly MarksheetStudent[],
  order: readonly string[],
): string[] {
  const present = new Set(
    students.flatMap((student) =>
      student.subjects.flatMap((subject) => subject.components.map((c) => c.component)),
    ),
  );
  return order.filter(
    (component) => component === "theory" || component === "practical" || present.has(component),
  );
}

export const attendanceRowsSchema = z.object({
  yearId: z.uuid(),
  classId: z.uuid(),
  examId: z.uuid().nullable(),
  rows: z
    .array(
      z
        .object({
          studentId: z.uuid(),
          workingDays: z.number().int().min(0).max(400).nullable(),
          presentDays: z.number().int().min(0).max(400).nullable(),
        })
        .refine(
          (row) =>
            row.workingDays === null ||
            (row.presentDays !== null && row.presentDays <= row.workingDays),
          {
            message: "Present days must be between 0 and the working days.",
            path: ["presentDays"],
          },
        ),
    )
    .min(1)
    .max(500),
});

export const attendanceQuerySchema = z.object({
  yearId: z.uuid(),
  classId: z.uuid(),
  examId: z.uuid().optional(),
});

export type AttendanceRow = {
  student_id: string;
  full_name: string;
  section_name: string | null;
  roll_no: number | null;
  working_days: number | null;
  present_days: number | null;
};

/** C4 (D-121): one section's days for the class teacher; no exam = the yearly report card. */
export const sectionAttendanceQuerySchema = z.object({
  yearId: z.uuid(),
  sectionId: z.uuid(),
  examId: z.uuid().optional(),
});

export type SectionAttendance = {
  section_id: string;
  section_name: string;
  class_id: string;
  class_name: string;
  /** Exams of the class the caller may pick (a Teacher: not drafts). */
  exams: { id: string; name: string; status: string }[];
  total: number;
  rows: AttendanceRow[];
};
