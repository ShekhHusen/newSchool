import type { SupabaseClient } from "@supabase/supabase-js";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { Database } from "@/lib/supabase/database.types";
import { AccountError } from "@/modules/accounts/account-service";
import { toAccountError } from "@/modules/accounts/server/accounts-db";
import type { AttendanceRow, MarksheetBatch, SectionAttendance } from "../marksheet";
import type { ResultView, SheetList } from "../schemas";

type Actor = { userId: string; ip: string };
type Db = SupabaseClient<Database>;
type PgError = { code?: string; message: string };
const sentence = (text: string) => `${text.charAt(0).toUpperCase()}${text.slice(1)}.`;

function resultsError(error: PgError): Error {
  if (error.code === "42501") return new AccountError("forbidden", "Not allowed for your role.");
  if (error.code === "P0002") return new AccountError("not_found", sentence(error.message));
  if (error.code === "23514" || error.code === "23505") {
    return new AccountError("conflict", sentence(error.message));
  }
  return toAccountError(error);
}

async function call(run: () => PromiseLike<{ data: unknown; error: PgError | null }>) {
  const { data, error } = await run();
  if (error) throw resultsError(error);
  return data;
}

export const examResults = async (supabase: Db, examId: string, offset: number, limit: number) =>
  (await call(() =>
    supabase.rpc("exam_results_view", { p_exam: examId, p_offset: offset, p_limit: limit }),
  )) as ResultView | null;

export const yearResults = async (
  supabase: Db,
  query: { yearId: string; classId: string },
  offset: number,
  limit: number,
) =>
  (await call(() =>
    supabase.rpc("year_results_view", {
      p_year: query.yearId,
      p_class: query.classId,
      p_offset: offset,
      p_limit: limit,
    }),
  )) as ResultView | null;

export const examSheets = async (supabase: Db, examId: string, offset: number, limit: number) =>
  (await call(() =>
    supabase.rpc("exam_sheets_list", { p_exam: examId, p_offset: offset, p_limit: limit }),
  )) as SheetList | null;

export const verifySheet = (
  actor: Actor,
  body: { examSubjectId: string; sectionId: string | null },
) =>
  call(() =>
    createAdminSupabase().rpc("marks_verify", {
      p_actor: actor.userId,
      p_exam_subject: body.examSubjectId,
      p_section: body.sectionId,
      p_ip: actor.ip,
    }),
  );

export const unverifySheet = (
  actor: Actor,
  body: { examSubjectId: string; sectionId: string | null; reason: string },
) =>
  call(() =>
    createAdminSupabase().rpc("marks_unverify", {
      p_actor: actor.userId,
      p_exam_subject: body.examSubjectId,
      p_section: body.sectionId,
      p_reason: body.reason,
      p_ip: actor.ip,
    }),
  );

export const publishExam = async (actor: Actor, examId: string) =>
  (await call(() =>
    createAdminSupabase().rpc("results_publish_exam", {
      p_actor: actor.userId,
      p_exam: examId,
      p_ip: actor.ip,
    }),
  )) as string;

export const publishYear = async (actor: Actor, body: { yearId: string; classId: string }) => {
  const { data, error } = await createAdminSupabase().rpc("results_publish_year", {
    p_actor: actor.userId,
    p_year: body.yearId,
    p_class: body.classId,
    p_ip: actor.ip,
  });
  if (error) {
    if (error.code === "22023") throw new AccountError("invalid", sentence(error.message));
    throw resultsError(error);
  }
  return data as string;
};

export const unpublish = (actor: Actor, publicationId: string, reason: string) =>
  call(() =>
    createAdminSupabase().rpc("results_unpublish", {
      p_actor: actor.userId,
      p_publication: publicationId,
      p_reason: reason,
      p_ip: actor.ip,
    }),
  );

export const marksheetPrint = async (
  supabase: Db,
  publicationId: string,
  query: { sectionId?: string; studentId?: string; offset: number; limit: number },
) =>
  (await call(() =>
    supabase.rpc("marksheet_print", {
      p_publication: publicationId,
      p_section: query.sectionId ?? null,
      p_student: query.studentId ?? null,
      p_offset: query.offset,
      p_limit: query.limit,
    }),
  )) as MarksheetBatch | null;

export const publishedResults = async (
  supabase: Db,
  query: { yearId?: string; classId?: string },
  offset: number,
  limit: number,
) =>
  (await call(() =>
    supabase.rpc("published_results_list", {
      p_year: query.yearId ?? null,
      p_class: query.classId ?? null,
      p_offset: offset,
      p_limit: limit,
    }),
  )) as { total: number; rows: Record<string, unknown>[] } | null;

export const attendanceEntries = async (
  supabase: Db,
  query: { yearId: string; classId: string; examId?: string },
  offset: number,
  limit: number,
) =>
  (await call(() =>
    supabase.rpc("result_attendance_list", {
      p_year: query.yearId,
      p_class: query.classId,
      p_exam: query.examId ?? null,
      p_offset: offset,
      p_limit: limit,
    }),
  )) as { total: number; rows: AttendanceRow[] } | null;

/** One section's typed days (C4): O/M any section; a Teacher only as its class teacher. */
export const sectionAttendance = async (
  supabase: Db,
  query: { yearId: string; sectionId: string; examId?: string },
  offset: number,
  limit: number,
) =>
  (await call(() =>
    supabase.rpc("result_attendance_sheet", {
      p_year: query.yearId,
      p_section: query.sectionId,
      p_exam: query.examId ?? null,
      p_offset: offset,
      p_limit: limit,
    }),
  )) as SectionAttendance | null;

export const saveAttendanceEntries = (
  actor: Actor,
  body: {
    yearId: string;
    classId: string;
    examId: string | null;
    rows: { studentId: string; workingDays: number | null; presentDays: number | null }[];
  },
) =>
  call(() =>
    createAdminSupabase().rpc("result_attendance_save", {
      p_actor: actor.userId,
      p_year: body.yearId,
      p_class: body.classId,
      p_exam: body.examId,
      p_rows: body.rows.map((row) => ({
        student_id: row.studentId,
        working_days: row.workingDays,
        present_days: row.presentDays,
      })) as never,
      p_ip: actor.ip,
    }),
  );
