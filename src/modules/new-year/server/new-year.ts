import type { SupabaseClient } from "@supabase/supabase-js";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { Database } from "@/lib/supabase/database.types";
import { AccountError } from "@/modules/accounts/account-service";
import { toAccountError } from "@/modules/accounts/server/accounts-db";
import type { Counts, HolidayDraft } from "../schemas";

type Actor = { userId: string; ip: string };
type Db = SupabaseClient<Database>;
type PgError = { code?: string; message: string };
const sentence = (text: string) => `${text.charAt(0).toUpperCase()}${text.slice(1)}.`;

function copyError(error: PgError): Error {
  if (error.code === "42501") return new AccountError("forbidden", sentence(error.message));
  if (error.code === "P0002") return new AccountError("not_found", sentence(error.message));
  if (error.code === "23514") return new AccountError("conflict", sentence(error.message));
  return toAccountError(error);
}

export async function previewCopy(
  supabase: Db,
  body: { fromId: string; toId: string; sections: string[] },
) {
  const { data, error } = await supabase.rpc("new_year_preview", {
    p_from: body.fromId,
    p_to: body.toId,
    p_sections: body.sections,
  });
  if (error) throw copyError(error);
  return data as Counts | null;
}

export async function runCopy(
  actor: Actor,
  body: { fromId: string; toId: string; sections: string[] },
) {
  const { data, error } = await createAdminSupabase().rpc("new_year_copy", {
    p_actor: actor.userId,
    p_from: body.fromId,
    p_to: body.toId,
    p_sections: body.sections,
    p_ip: actor.ip,
  });
  if (error) throw copyError(error);
  return data as Counts & { run_id: string };
}

export async function holidayDrafts(supabase: Db, toId: string, offset: number, limit: number) {
  const { data, error } = await supabase.rpc("new_year_holiday_drafts", {
    p_to: toId,
    p_offset: offset,
    p_limit: limit,
  });
  if (error) throw new Error(`holiday drafts failed: ${error.message}`);
  return data as { total: number; rows: HolidayDraft[] } | null;
}

export async function confirmHoliday(actor: Actor, id: string) {
  const { error } = await createAdminSupabase().rpc("new_year_holiday_confirm", {
    p_actor: actor.userId,
    p_event: id,
    p_ip: actor.ip,
  });
  if (error) throw copyError(error);
}
