import type { SupabaseClient } from "@supabase/supabase-js";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { Database } from "@/lib/supabase/database.types";
import { AccountError } from "@/modules/accounts/account-service";
import { toAccountError } from "@/modules/accounts/server/accounts-db";
import type { Band } from "../bands";
import type { ComponentMarks } from "../components";
import type { GradingConfig, GradingSettings } from "../settings";
import { DEFAULT_SYMBOL_PATTERN, type SymbolToken } from "../symbol";

type Actor = { userId: string; ip: string };
type PgError = { code?: string; message: string };

export function gradingError(error: PgError): Error {
  if (error.code === "42501") {
    return new AccountError("forbidden", "Only the Owner or Manager can change this.");
  }
  if (error.code === "P0002") return new AccountError("not_found", "This record was not found.");
  if (error.code === "23514") return new AccountError("invalid", "A value is not allowed.");
  return toAccountError(error);
}

const toNumber = (value: unknown) =>
  typeof value === "string" ? Number(value) : (value as number);

/** Stored numerics come back as strings or numbers; the app works with numbers. */
export function normaliseBands(raw: unknown): Band[] {
  return ((raw ?? []) as Record<string, unknown>[]).map((row) => ({
    min_percent: toNumber(row.min_percent),
    max_percent: toNumber(row.max_percent),
    grade: String(row.grade ?? ""),
    grade_point: toNumber(row.grade_point),
    division: String(row.division ?? ""),
    remark: (row.remark as string | null) ?? null,
  }));
}

/** Settings and bands in force for the caller's school (defaults when none stored). */
export async function getGradingConfig(supabase: SupabaseClient<Database>): Promise<GradingConfig> {
  const { data, error } = await supabase.rpc("grading_config");
  if (error || !data) throw new Error(`grading config read failed: ${error?.message ?? "empty"}`);
  const raw = data as Record<string, unknown>;
  return {
    settings: raw.settings as GradingSettings,
    bands: normaliseBands(raw.bands),
    bands_are_default: raw.bands_are_default === true,
    settings_are_default: raw.settings_are_default === true,
    symbol_pattern: (raw.symbol_pattern as SymbolToken[] | undefined) ?? DEFAULT_SYMBOL_PATTERN,
  };
}

export async function saveGrading(
  actor: Actor,
  body: { settings?: GradingSettings; bands?: Band[] },
): Promise<void> {
  const { error } = await createAdminSupabase().rpc("grading_save", {
    p_actor: actor.userId,
    p_settings: (body.settings ?? null) as never,
    p_bands: (body.bands ?? null) as never,
    p_ip: actor.ip,
  });
  if (error) throw gradingError(error);
}

export async function resetBands(actor: Actor): Promise<void> {
  const { error } = await createAdminSupabase().rpc("grading_reset_bands", {
    p_actor: actor.userId,
    p_ip: actor.ip,
  });
  if (error) throw gradingError(error);
}

export async function saveClassSubjectMarks(
  actor: Actor,
  classSubjectId: string,
  body: { credit_hours: number | null; components: ComponentMarks[] },
): Promise<void> {
  const { error } = await createAdminSupabase().rpc("class_subject_marks_save", {
    p_actor: actor.userId,
    p_class_subject_id: classSubjectId,
    p_credit_hours: body.credit_hours,
    p_components: body.components as never,
    p_ip: actor.ip,
  });
  if (error) throw gradingError(error);
}
