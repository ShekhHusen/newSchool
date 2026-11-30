import type { SupabaseClient } from "@supabase/supabase-js";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { Database } from "@/lib/supabase/database.types";
import { AccountError } from "@/modules/accounts/account-service";
import { toAccountError } from "@/modules/accounts/server/accounts-db";
import { yearRowSchema, type YearKind, type YearRow } from "../schemas";

const TABLE = { fiscal: "fiscal_years", academic: "academic_years" } as const;

/** The school's years, newest first (RLS: own school). A school has a few dozen at most. */
export async function listYears(
  supabase: SupabaseClient<Database>,
  kind: YearKind,
): Promise<YearRow[]> {
  const { data, error } = await supabase
    .from(TABLE[kind])
    .select("id, label_bs, start_date, end_date, status")
    .order("start_date", { ascending: false })
    .limit(100);
  if (error) throw new Error(`years read failed: ${error.message}`);
  return yearRowSchema.array().parse(data ?? []);
}

export async function renameYear(
  actor: { userId: string; ip: string },
  kind: YearKind,
  yearId: string,
  label: string,
) {
  const { error } = await createAdminSupabase().rpc("rename_year", {
    p_actor: actor.userId,
    p_kind: kind,
    p_year_id: yearId,
    p_label: label,
    p_ip: actor.ip,
  });
  if (error) {
    if (error.code === "23505") {
      throw new AccountError("conflict", "Another year already has this label.");
    }
    throw toAccountError(error);
  }
}

export type YearsNotice = {
  calendarMissing: boolean;
  message?: string;
  next: { label: string; status: string; startDate: string } | null;
} | null;

/** Lazy daily job (Field Sheet Q1): today's years exist; next year as draft near year end. */
export async function ensureYearsToday(
  supabase: SupabaseClient<Database>,
  createDays: number,
): Promise<YearsNotice> {
  return (await runEnsureYears(supabase, createDays)).notice;
}

async function runEnsureYears(
  supabase: SupabaseClient<Database>,
  createDays: number,
): Promise<{ ok: boolean; notice: YearsNotice }> {
  const { data, error } = await supabase.rpc("ensure_years_today", { p_create_days: createDays });
  if (error) {
    console.error("ensure years failed", error.message);
    return { ok: false, notice: null };
  }
  return { ok: true, notice: (data as YearsNotice) ?? null };
}

/** True when the layout shows something for this answer (YearNotice). */
export const noticeShows = (notice: YearsNotice): boolean =>
  Boolean(notice && (notice.calendarMissing || notice.next?.status === "draft"));

/**
 * Perf phase 2: the schools whose years were checked today with nothing to show, kept in
 * this server's memory only (key: school, the create-days setting and the Nepal date; no
 * cookie or anything from the browser). Lost on restart, one per server instance.
 */
const checkedToday = new Map<string, string>();

/**
 * D-039 unchanged, but at most once a day per school while there is nothing to show: the
 * first signed-in page of the day (per server) runs `ensure_years_today` as before; when
 * it answers "nothing to show", later pages that day skip it. While a notice shows (next
 * year created as draft, or the calendar lacks the next year) or after an error it runs on
 * every page, as before. A new day, or another create-days setting, runs it again.
 */
export async function ensureYearsOncePerDay(
  supabase: SupabaseClient<Database>,
  createDays: number,
  schoolId: string,
  today: string,
): Promise<{ notice: YearsNotice; skipped: boolean }> {
  const key = `${schoolId}:${createDays}`;
  if (checkedToday.get(key) === today) return { notice: null, skipped: true };
  const result = await runEnsureYears(supabase, createDays);
  if (result.ok && !noticeShows(result.notice)) checkedToday.set(key, today);
  else checkedToday.delete(key);
  return { notice: result.notice, skipped: false };
}

/** Tests only: forget the daily marks. */
export function resetEnsureYearsMemory(): void {
  checkedToday.clear();
}
