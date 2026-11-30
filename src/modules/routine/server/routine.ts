import type { SupabaseClient } from "@supabase/supabase-js";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { Database } from "@/lib/supabase/database.types";
import { AccountError } from "@/modules/accounts/account-service";
import { toAccountError } from "@/modules/accounts/server/accounts-db";
import { listYears } from "@/modules/organization/server/years";
import { currentAndPrevious, pickRoutineYear, type RoutineYearChoice } from "../routine-year";
import type { Bell, Clash, Slot, TeacherWeek } from "../schemas";

type Actor = { userId: string; ip: string };
type Db = SupabaseClient<Database>;
type PgError = { code?: string; message: string };
const sentence = (text: string) => `${text.charAt(0).toUpperCase()}${text.slice(1)}.`;

function routineError(error: PgError): Error {
  if (error.code === "42501")
    return new AccountError("forbidden", "Only the Owner or Manager can change the routine.");
  if (error.code === "P0002") return new AccountError("not_found", sentence(error.message));
  if (error.code === "23505")
    return new AccountError("conflict", "This class already has a period here.");
  if (error.code === "23514") return new AccountError("conflict", sentence(error.message));
  return toAccountError(error);
}

export async function routineGrid(
  supabase: Db,
  query: { yearId: string; classId: string; sectionId?: string },
) {
  const { data, error } = await supabase.rpc("routine_grid", {
    p_year: query.yearId,
    p_class: query.classId,
    p_section: query.sectionId ?? null,
  });
  if (error) throw new Error(`routine read failed: ${error.message}`);
  return data as { slots: Slot[] } | null;
}

export async function routineCheck(supabase: Db, id: string | null, slot: Record<string, unknown>) {
  const { data, error } = await supabase.rpc("routine_check", {
    p_id: id as string,
    p_values: slot as never,
  });
  if (error) throw new Error(`routine check failed: ${error.message}`);
  return (data as Clash[] | null) ?? null;
}

export async function saveSlot(
  actor: Actor,
  id: string | null,
  slot: Record<string, unknown>,
  confirmClash: boolean,
) {
  const { data, error } = await createAdminSupabase().rpc("routine_save", {
    p_actor: actor.userId,
    p_id: id,
    p_values: slot as never,
    p_confirm_clash: confirmClash,
    p_ip: actor.ip,
  });
  if (error) throw routineError(error);
  return data as { id: string; clashes: Clash[] };
}

export async function deleteSlot(actor: Actor, id: string) {
  const { error } = await createAdminSupabase().rpc("routine_delete", {
    p_actor: actor.userId,
    p_id: id,
    p_ip: actor.ip,
  });
  if (error) throw routineError(error);
}

export async function teacherWeek(supabase: Db, query: { yearId: string; teacherId?: string }) {
  const { data, error } = await supabase.rpc("routine_teacher_week", {
    p_year: query.yearId,
    p_teacher: query.teacherId ?? null,
  });
  if (error) throw new Error(`teacher routine read failed: ${error.message}`);
  return data as TeacherWeek | null;
}

export async function readBells(supabase: Db) {
  const { data, error } = await supabase.rpc("routine_bells");
  if (error) throw new Error(`bell timings read failed: ${error.message}`);
  return data as Bell[] | null;
}

export async function saveBells(actor: Actor, bells: readonly Bell[]) {
  const { data, error } = await createAdminSupabase().rpc("routine_bells_save", {
    p_actor: actor.userId,
    p_bells: bells as never,
    p_ip: actor.ip,
  });
  if (error) {
    if (error.code === "42501")
      throw new AccountError("forbidden", "Only the Owner or Manager can change the bell timings.");
    if (error.code === "22023") throw new AccountError("invalid", sentence(error.message));
    throw routineError(error);
  }
  return data as Bell[];
}

/**
 * D-163: the year the Routine page opens on (D-039 viewing fallback, nothing copied).
 * Reads the school's years and whether this year and last year have a routine entry,
 * through the signed-in user's client (RLS: own school only).
 */
export async function routineYearChoice(supabase: Db, today: string): Promise<RoutineYearChoice> {
  const years = await listYears(supabase, "academic");
  const { current, previous } = currentAndPrevious(years, today);
  const ids = [current?.id, previous?.id].filter((id): id is string => Boolean(id));
  const filled = new Set<string>();
  for (const id of ids) {
    // class_routines is not in the generated types yet (`pnpm db:types` on the owner's PC).
    const { data, error } = await (supabase as unknown as SupabaseClient)
      .from("class_routines")
      .select("id")
      .eq("academic_year_id", id)
      .limit(1);
    if (error) throw new Error(`routine years read failed: ${error.message}`);
    if ((data ?? []).length > 0) filled.add(id);
  }
  return pickRoutineYear(years, today, filled);
}
