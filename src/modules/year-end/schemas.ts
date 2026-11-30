import { z } from "zod";

/** Year-end rollover (T3.9, D-117). */
export const previewQuerySchema = z.object({ fiscalYearId: z.uuid() });
export const overrideSchema = z
  .object({
    academicYearId: z.uuid(),
    studentId: z.uuid(),
    action: z.enum(["promote", "stay", "passed_out"]).nullable(),
    toClassId: z.uuid().nullable().default(null),
    reason: z.string().trim().max(300).nullable().default(null),
  })
  .refine((body) => body.action === null || (body.reason ?? "").length >= 3, {
    message: "Give a reason (at least 3 characters).",
    path: ["reason"],
  });
export const closeSchema = z.object({
  fiscalYearId: z.uuid(),
  confirm: z.string().trim().min(1, "Type the year to confirm."),
  reason: z.string().trim().min(3, "Give a reason (at least 3 characters).").max(300),
});

export type Check = { key: string; label: string; ok: boolean; count: number; sample: unknown[] };
export type PlanRow = {
  student_id: string;
  full_name: string;
  student_no: string;
  class_id: string;
  class_name: string;
  section_name: string | null;
  result: "PASS" | "FAIL" | "ABSENT" | null;
  default_action: "promote" | "stay" | "passed_out";
  override_action: "promote" | "stay" | "passed_out" | null;
  override_reason: string | null;
  action: "promote" | "stay" | "passed_out";
  to_class_id: string | null;
  to_class_name: string | null;
};
export type Preview = {
  fiscal_year_id: string;
  academic_year_id: string;
  label: string;
  status: string;
  end_date: string;
  readiness: { ready: boolean; checks: Check[] };
  run: { id: string; run_at: string; reason: string; result: Record<string, number> | null } | null;
  counts: { promote: number; stay: number; passed_out: number; overridden: number };
  total: number;
  rows: PlanRow[];
};

export const ACTION_LABEL = {
  promote: "Promote",
  stay: "Stays",
  passed_out: "Passed out",
} as const;
