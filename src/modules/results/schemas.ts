import { z } from "zod";

/**
 * Result shapes exactly as the database returns them (results_compute, D-113). The app
 * never computes a result: it only shows these figures.
 */
export type ComponentResult = {
  component: string;
  full_marks: number | string;
  pass_marks: number | string;
  obtained: number | string;
  absent: boolean;
  percentage: number | string | null;
  grade: string | null;
  reaches_pass: boolean;
};

export type SubjectResult = {
  class_subject_id: string;
  subject_name: string;
  subject_code: string;
  credit_hours: number | string | null;
  full_marks: number | string;
  obtained: number | string;
  percentage: number | string | null;
  grade: string | null;
  grade_point: number | string | null;
  passed: boolean;
  absent: boolean;
  highest: number | string | null;
  components: ComponentResult[];
};

export type StudentResult = {
  student_id: string;
  full_name: string;
  section_id: string | null;
  section_name: string | null;
  roll_no: number | null;
  total: number | string;
  full_total: number | string;
  percentage: number | string | null;
  cgpa: number | string | null;
  grade: string | null;
  grade_point: number | string | null;
  division: string | null;
  result: "PASS" | "FAIL" | "ABSENT";
  rank: number;
  missing_subjects: number;
  subjects: SubjectResult[];
};

export type ResultView = {
  mode: "terminal" | "weighted" | "unweighted";
  published: boolean;
  publication_id?: string;
  published_at?: string;
  exam_name?: string;
  exam_status?: string;
  unverified?: number;
  missing?: number;
  error?: string;
  exams?: { exam_id: string; name: string; weightage: number | string | null }[];
  settings?: Record<string, unknown>;
  bands?: {
    min_percent: number;
    max_percent: number;
    grade: string;
    grade_point: number;
    division: string;
    remark: string | null;
  }[];
  subjects?: { class_subject_id: string; subject_name: string; highest: number | string | null }[];
  total: number;
  students: StudentResult[];
};

export type SheetRow = {
  exam_subject_id: string;
  subject_name: string;
  section_id: string | null;
  section_name: string | null;
  status: "open" | "submitted" | "verified";
};
export type SheetList = { total: number; counts: Record<string, number>; rows: SheetRow[] };

export const verifySchema = z.object({ examSubjectId: z.uuid(), sectionId: z.uuid().nullable() });
export const reasonSchema = z.object({
  reason: z.string().trim().min(3, "Give a reason (at least 3 characters).").max(300),
});
export const unverifySchema = verifySchema.extend(reasonSchema.shape);
export const yearQuerySchema = z.object({ yearId: z.uuid(), classId: z.uuid() });

/** Display only: a stored figure with 2 decimals ("—" when empty). */
export const fixed2 = (value: number | string | null | undefined) =>
  value === null || value === undefined || value === "" ? "—" : Number(value).toFixed(2);
/** Display only: marks without trailing zeros (97.5, 40). */
export const marksText = (value: number | string | null | undefined) =>
  value === null || value === undefined || value === "" ? "—" : String(Number(value));
