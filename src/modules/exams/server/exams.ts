import type { NextResponse } from "next/server";
import type { SupabaseClient } from "@supabase/supabase-js";
import { screenDef, type ScreenDef } from "@/config/form-fields";
import { validationError } from "@/lib/errors";
import type { Role } from "@/lib/roles";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { Database } from "@/lib/supabase/database.types";
import { AccountError } from "@/modules/accounts/account-service";
import { buildRecordSchema, type FieldValue } from "@/modules/form-config/field-config";
import { loadScreenConfig } from "@/modules/form-config/server/load-config";
import type { ComponentMarks } from "@/modules/grading/components";
import { gradingError } from "@/modules/grading/server/grading";
import type { SymbolToken } from "@/modules/grading/symbol";
import {
  examCreateExtraSchema,
  type ExamDetail,
  type ExamRow,
  type ExamSubjectRow,
} from "../schemas";

type Actor = { userId: string; ip: string };
type PgError = { code?: string; message: string };
type Db = SupabaseClient<Database>;

function examError(error: PgError): Error {
  if (error.code === "23505") {
    return new AccountError(
      "conflict",
      "This class already has this exam in the year (each terminal and the final once; names unique).",
    );
  }
  if (error.code === "23514" && !/violates check constraint/.test(error.message)) {
    return new AccountError(
      "conflict",
      `${error.message.charAt(0).toUpperCase()}${error.message.slice(1)}.`,
    );
  }
  if (error.code === "23514") {
    return new AccountError(
      "invalid",
      "A value is not allowed (end date before start, or weightage above 100).",
    );
  }
  return gradingError(error);
}

/**
 * Exam body from the request: Configure fields of the "exams" screen (name, dates,
 * weightage) plus, on create, year, class, kind and terminal number.
 */
export async function parseExamBody(
  supabase: Db,
  roles: readonly Role[],
  body: unknown,
  create: boolean,
): Promise<
  { ok: true; values: Record<string, FieldValue> } | { ok: false; response: NextResponse }
> {
  const record = (body && typeof body === "object" ? body : {}) as Record<string, unknown>;
  const config = await loadScreenConfig(supabase, screenDef("exams") as ScreenDef, roles);
  const extraKeys = ["academic_year_id", "class_id", "kind", "terminal_no"];
  let values: Record<string, FieldValue> = {};
  if (create) {
    const extra = examCreateExtraSchema.safeParse(record);
    if (!extra.success) return { ok: false, response: validationError(extra.error) };
    values = { ...extra.data };
  }
  const rest = Object.fromEntries(
    Object.entries(record).filter(([key]) => !extraKeys.includes(key)),
  );
  const parsed = buildRecordSchema(config.fields, { partial: !create }).safeParse(rest);
  if (!parsed.success) return { ok: false, response: validationError(parsed.error) };
  return { ok: true, values: { ...values, ...parsed.data } };
}

export async function listExams(
  supabase: Db,
  query: { yearId?: string; classId?: string; kind?: string; offset: number; limit: number },
): Promise<{ rows: ExamRow[]; total: number }> {
  const { data, error } = await supabase.rpc("list_exams", {
    p_year: query.yearId ?? null,
    p_class: query.classId ?? null,
    p_kind: query.kind ?? null,
    p_offset: query.offset,
    p_limit: query.limit,
  });
  if (error) throw new Error(`exam list failed: ${error.message}`);
  const raw = data as { rows: ExamRow[]; total: number };
  return { rows: raw.rows, total: Number(raw.total) };
}

export async function examDetail(supabase: Db, examId: string): Promise<ExamDetail | null> {
  const { data, error } = await supabase.rpc("exam_detail", { p_exam_id: examId });
  if (error) throw new Error(`exam detail failed: ${error.message}`);
  return (data as ExamDetail | null) ?? null;
}

export async function examSubjects(
  supabase: Db,
  examId: string,
  paging: { offset: number; limit: number },
): Promise<{ rows: ExamSubjectRow[]; total: number }> {
  const { data, error } = await supabase.rpc("exam_subjects_page", {
    p_exam_id: examId,
    p_offset: paging.offset,
    p_limit: paging.limit,
  });
  if (error) throw new Error(`exam subjects failed: ${error.message}`);
  const raw = data as { rows: ExamSubjectRow[]; total: number };
  return { rows: raw.rows, total: Number(raw.total) };
}

export async function saveExam(
  actor: Actor,
  id: string | null,
  values: Record<string, FieldValue>,
) {
  const { data, error } = await createAdminSupabase().rpc("exam_save", {
    p_actor: actor.userId,
    p_id: id,
    p_values: values,
    p_ip: actor.ip,
  });
  if (error) throw examError(error);
  return data as string;
}

export async function deleteExam(actor: Actor, id: string) {
  const { error } = await createAdminSupabase().rpc("exam_delete", {
    p_actor: actor.userId,
    p_exam_id: id,
    p_ip: actor.ip,
  });
  if (error) throw examError(error);
}

export async function saveExamSubject(
  actor: Actor,
  id: string,
  body: { credit_hours: number | null; paper_date: string | null; components: ComponentMarks[] },
) {
  const { error } = await createAdminSupabase().rpc("exam_subject_save", {
    p_actor: actor.userId,
    p_exam_subject_id: id,
    p_credit_hours: body.credit_hours,
    p_paper_date: body.paper_date,
    p_components: body.components as never,
    p_ip: actor.ip,
  });
  if (error) throw examError(error);
}

export async function removeExamSubject(actor: Actor, id: string) {
  const { error } = await createAdminSupabase().rpc("exam_subject_remove", {
    p_actor: actor.userId,
    p_exam_subject_id: id,
    p_ip: actor.ip,
  });
  if (error) throw examError(error);
}

export async function syncExamSubjects(actor: Actor, examId: string): Promise<number> {
  const { data, error } = await createAdminSupabase().rpc("exam_sync_subjects", {
    p_actor: actor.userId,
    p_exam_id: examId,
    p_ip: actor.ip,
  });
  if (error) throw examError(error);
  return Number(data ?? 0);
}

export async function saveSymbolPattern(actor: Actor, pattern: SymbolToken[]) {
  const { error } = await createAdminSupabase().rpc("symbol_pattern_save", {
    p_actor: actor.userId,
    p_pattern: pattern as never,
    p_ip: actor.ip,
  });
  if (error) throw gradingError(error);
}
