import type { SupabaseClient } from "@supabase/supabase-js";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { Database } from "@/lib/supabase/database.types";
import { AccountError } from "@/modules/accounts/account-service";
import { gradingError } from "@/modules/grading/server/grading";
import type { AdmitCardBatch, RollPage, SymbolPage } from "../numbers";

type Actor = { userId: string; ip: string };
type Db = SupabaseClient<Database>;
type PgError = { code?: string; message: string };

const sentence = (text: string) => `${text.charAt(0).toUpperCase()}${text.slice(1)}.`;

function numbersError(error: PgError, duplicate: string): Error {
  if (error.code === "23505") {
    return new AccountError(
      "conflict",
      /symbol number/.test(error.message) ? sentence(error.message) : duplicate,
    );
  }
  if (error.code === "23514" && !/violates check constraint/.test(error.message)) {
    return new AccountError("conflict", sentence(error.message));
  }
  if (error.code === "42501") {
    return new AccountError(
      "forbidden",
      "Not allowed for your role (a locked number needs the Owner).",
    );
  }
  return gradingError(error);
}

export async function listRolls(
  supabase: Db,
  query: { yearId: string; classId: string; sectionId?: string; offset: number; limit: number },
): Promise<RollPage> {
  const { data, error } = await supabase.rpc("roll_list", {
    p_year: query.yearId,
    p_class: query.classId,
    p_section: query.sectionId ?? null,
    p_offset: query.offset,
    p_limit: query.limit,
  });
  if (error) throw new Error(`roll list failed: ${error.message}`);
  const raw = (data ?? { rows: [], total: 0, without_roll: 0 }) as RollPage;
  return { ...raw, total: Number(raw.total), without_roll: Number(raw.without_roll) };
}

export async function setRoll(
  actor: Actor,
  body: { yearId: string; studentId: string; rollNo: number | null },
) {
  const { error } = await createAdminSupabase().rpc("roll_set", {
    p_actor: actor.userId,
    p_year: body.yearId,
    p_student: body.studentId,
    p_roll: body.rollNo,
    p_ip: actor.ip,
  });
  if (error)
    throw numbersError(error, "This roll number is already used in the section this year.");
}

export async function autoAssignRolls(
  actor: Actor,
  body: { yearId: string; classId: string; sectionId: string | null },
): Promise<number> {
  const { data, error } = await createAdminSupabase().rpc("roll_auto_assign", {
    p_actor: actor.userId,
    p_year: body.yearId,
    p_class: body.classId,
    p_section: body.sectionId,
    p_ip: actor.ip,
  });
  if (error) throw numbersError(error, "A roll number is already used in the section this year.");
  return Number(data ?? 0);
}

export async function listSymbols(
  supabase: Db,
  examId: string,
  query: { sectionId?: string; offset: number; limit: number },
): Promise<SymbolPage | null> {
  const { data, error } = await supabase.rpc("symbol_list", {
    p_exam: examId,
    p_section: query.sectionId ?? null,
    p_offset: query.offset,
    p_limit: query.limit,
  });
  if (error) throw new Error(`symbol list failed: ${error.message}`);
  if (!data) return null;
  const raw = data as SymbolPage;
  return {
    ...raw,
    total: Number(raw.total),
    without_symbol: Number(raw.without_symbol),
    without_roll: Number(raw.without_roll),
  };
}

export async function generateSymbols(actor: Actor, examId: string, mode: "missing" | "all") {
  const { data, error } = await createAdminSupabase().rpc("symbols_generate", {
    p_actor: actor.userId,
    p_exam: examId,
    p_mode: mode,
    p_ip: actor.ip,
  });
  if (error) throw numbersError(error, "Two students would get the same symbol number.");
  return data as { generated: number; skipped_no_roll: number };
}

export async function setSymbol(
  actor: Actor,
  examId: string,
  body: { studentId: string; symbolNo: string; reason: string | null },
) {
  const { error } = await createAdminSupabase().rpc("symbol_set", {
    p_actor: actor.userId,
    p_exam: examId,
    p_student: body.studentId,
    p_symbol: body.symbolNo,
    p_reason: body.reason,
    p_ip: actor.ip,
  });
  if (error) throw numbersError(error, "This symbol number is already used in this exam.");
}

export async function setExamStatus(actor: Actor, examId: string, status: "draft" | "open") {
  const { error } = await createAdminSupabase().rpc("exam_set_status", {
    p_actor: actor.userId,
    p_exam: examId,
    p_status: status,
    p_ip: actor.ip,
  });
  if (error) {
    if (error.code === "42501") {
      throw new AccountError("forbidden", "Only the Owner can put an open exam back to draft.");
    }
    throw numbersError(error, "");
  }
}

export async function saveInstructions(actor: Actor, text: string) {
  const { error } = await createAdminSupabase().rpc("admit_card_instructions_save", {
    p_actor: actor.userId,
    p_text: text || null,
    p_ip: actor.ip,
  });
  if (error) throw gradingError(error);
}

export async function admitCards(
  supabase: Db,
  examId: string,
  query: { sectionId?: string; offset: number; limit: number },
): Promise<AdmitCardBatch | null> {
  const { data, error } = await supabase.rpc("admit_cards_print", {
    p_exam: examId,
    p_section: query.sectionId ?? null,
    p_offset: query.offset,
    p_limit: query.limit,
  });
  if (error) throw new Error(`admit cards failed: ${error.message}`);
  return (data as AdmitCardBatch | null) ?? null;
}
