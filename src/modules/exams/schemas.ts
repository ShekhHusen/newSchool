import { z } from "zod";
import { adToBs, formatBs } from "@/lib/dates-bs";
import {
  componentListSchema,
  creditHoursSchema,
  type ComponentMarks,
} from "@/modules/grading/components";

/** Exam kinds (D-105): four terminals, one final, any number of class tests. */
export const EXAM_KINDS = [
  { value: "terminal", label: "Terminal" },
  { value: "final", label: "Final" },
  { value: "class_test", label: "Class test" },
] as const;
export type ExamKind = (typeof EXAM_KINDS)[number]["value"];
export const EXAM_STATUS_LABEL: Record<string, string> = {
  draft: "Draft",
  open: "Open",
  closed: "Closed",
};

export const examKindLabel = (kind: string, terminalNo: number | null) =>
  kind === "terminal" && terminalNo
    ? `Terminal ${terminalNo}`
    : (EXAM_KINDS.find((item) => item.value === kind)?.label ?? kind);

/** The parts of a new exam that are not Configure fields (registry screen "exams"). */
export const examCreateExtraSchema = z
  .object({
    academic_year_id: z.uuid("Choose the academic year."),
    class_id: z.uuid("Choose the class."),
    kind: z.enum(["terminal", "final", "class_test"], "Choose the kind of exam."),
    terminal_no: z.number().int().min(1).max(4).nullable().default(null),
  })
  .refine((body) => body.kind !== "terminal" || body.terminal_no !== null, {
    message: "Choose the terminal number (1 to 4).",
    path: ["terminal_no"],
  })
  .transform((body) => ({
    ...body,
    terminal_no: body.kind === "terminal" ? body.terminal_no : null,
  }));

export const examListQuerySchema = z.object({
  yearId: z.uuid().optional(),
  classId: z.uuid().optional(),
  kind: z.enum(["terminal", "final", "class_test"]).optional(),
});

const isoDate = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/, "Paper date: enter a valid date.")
  .refine(
    (value) => !Number.isNaN(Date.parse(`${value}T00:00:00Z`)),
    "Paper date: enter a valid date.",
  );

/** PUT /exam-subjects/:id — Marks Setup of one subject of an exam. */
export const examSubjectSaveSchema = z.object({
  credit_hours: creditHoursSchema,
  paper_date: isoDate.nullable().default(null),
  components: componentListSchema,
});

export type ExamRow = {
  id: string;
  kind: ExamKind;
  terminal_no: number | null;
  name: string;
  start_date: string;
  end_date: string;
  weightage: number | string | null;
  status: string;
  class_id: string;
  class_name: string;
  academic_year_id: string;
  year_label: string;
  subject_count: number;
};

export type ExamDetail = Omit<ExamRow, "subject_count"> & {
  class_code: string | null;
  year_start: string;
  year_end: string;
  year_weightage_total: number | string;
  subject_count: number;
  missing_subjects: number;
};

export type ExamSubjectRow = {
  id: string;
  class_subject_id: string;
  subject_name: string;
  subject_code: string;
  credit_hours: number | string | null;
  paper_date: string | null;
  components: ComponentMarks[];
};

/** AD date shown in BS, e.g. "12 Baisakh 2083"; "—" when empty. */
export const bsDate = (ad: string | null | undefined) =>
  ad ? formatBs(adToBs(ad), "D MMMM YYYY") : "—";
