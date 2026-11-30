import { z } from "zod";
import type { ComponentMarks } from "@/modules/grading/components";

export type AcademicKind = "classes" | "sections" | "subjects" | "class_subjects";

/** Registry screen of each kind (sections have only core fields, no Configure). */
export const SCREEN_OF: Record<AcademicKind, string | null> = {
  classes: "classes",
  sections: null,
  subjects: "subjects",
  class_subjects: "class_subjects",
};

export const sectionSchema = z.object({
  class_id: z.uuid(),
  name: z.string().trim().min(1, "Enter the section name.").max(30),
});
export const sectionEditSchema = sectionSchema.pick({ name: true });

/** Class subject: which class and subject (create), and the teacher (any time). */
export const classSubjectLinkSchema = z.object({
  class_id: z.uuid(),
  subject_id: z.uuid(),
  teacher_employee_id: z.uuid().nullable().default(null),
});
export const teacherSchema = z.object({ teacher_employee_id: z.uuid().nullable() });

export const classTeacherSchema = z.object({
  sectionId: z.uuid(),
  teacherEmployeeId: z.uuid().nullable(),
});

export const archiveSchema = z.object({ archived: z.boolean() });

export const listQuerySchema = z.object({
  q: z.string().trim().max(100).optional(),
  archived: z.enum(["0", "1"]).default("0"),
});

export const LOOKUP_KINDS = ["provinces", "districts", "municipalities"] as const;
export const lookupQuerySchema = z.object({
  kind: z.enum(LOOKUP_KINDS),
  parent: z.coerce.number().int().positive().optional(),
});

export type ClassRow = {
  id: string;
  name: string;
  display_order: number;
  class_group?: string | null;
  archived_at: string | null;
};

export type SubjectRow = {
  id: string;
  name: string;
  code: string;
  archived_at: string | null;
} & Record<string, unknown>;

export type ClassDetail = {
  class: ClassRow;
  sections: {
    id: string;
    name: string;
    archived_at: string | null;
    teacher: { id: string; name: string; code: string } | null;
  }[];
  subjects: ({
    id: string;
    subject_id: string;
    subject_name: string;
    subject_code: string;
    teacher_employee_id: string | null;
    teacher_name: string | null;
    teacher_code: string | null;
    credit_hours_in_force: number | string | null;
    components: ComponentMarks[];
  } & Record<string, unknown>)[];
};

/** "This name is already used" per kind, for 23505. */
export const DUPLICATE_MESSAGE: Record<AcademicKind, string> = {
  classes: "A class with this name already exists.",
  sections: "This class already has a section with this name.",
  subjects: "A subject with this name or code already exists.",
  class_subjects: "This subject is already in the class.",
};
