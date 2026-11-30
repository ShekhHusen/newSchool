import type { SupabaseClient } from "@supabase/supabase-js";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { Database } from "@/lib/supabase/database.types";
import { AccountError } from "@/modules/accounts/account-service";
import { toAccountError } from "@/modules/accounts/server/accounts-db";
import type { Preview } from "../schemas";

type Actor = { userId: string; ip: string };
type PgError = { code?: string; message: string };
const sentence = (text: string) => `${text.charAt(0).toUpperCase()}${text.slice(1)}.`;

function yearEndError(error: PgError): Error {
  if (error.code === "42501")
    return new AccountError("forbidden", "Only the Owner can close the year.");
  if (error.code === "P0002") return new AccountError("not_found", sentence(error.message));
  if (error.code === "23514") return new AccountError("conflict", sentence(error.message));
  return toAccountError(error);
}

export async function yearEndPreview(
  supabase: SupabaseClient<Database>,
  fiscalYearId: string,
  offset: number,
  limit: number,
) {
  const { data, error } = await supabase.rpc("year_end_preview", {
    p_fy: fiscalYearId,
    p_offset: offset,
    p_limit: limit,
  });
  if (error) throw new Error(`year-end preview failed: ${error.message}`);
  return data as Preview | null;
}

export async function setOverride(
  actor: Actor,
  body: {
    academicYearId: string;
    studentId: string;
    action: string | null;
    toClassId: string | null;
    reason: string | null;
  },
) {
  const { error } = await createAdminSupabase().rpc("promotion_override_set", {
    p_actor: actor.userId,
    p_year: body.academicYearId,
    p_student: body.studentId,
    p_action: body.action,
    p_to_class: body.toClassId,
    p_reason: body.reason,
    p_ip: actor.ip,
  });
  if (error) {
    if (error.code === "42501")
      throw new AccountError("forbidden", "Only the Owner or Manager can change the plan.");
    throw yearEndError(error);
  }
}

export async function closeYear(
  actor: Actor,
  body: { fiscalYearId: string; confirm: string; reason: string },
) {
  const { data, error } = await createAdminSupabase().rpc("year_end_close", {
    p_actor: actor.userId,
    p_fy: body.fiscalYearId,
    p_confirm: body.confirm,
    p_reason: body.reason,
    p_ip: actor.ip,
  });
  if (error) throw yearEndError(error);
  return data as string;
}
