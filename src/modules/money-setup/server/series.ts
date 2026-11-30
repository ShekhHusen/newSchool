import { screenDef, type ScreenDef } from "@/config/form-fields";
import { validationError } from "@/lib/errors";
import type { Role } from "@/lib/roles";
import { createAdminSupabase } from "@/lib/supabase/admin";
import { ruleError } from "@/lib/supabase/rule-error";
import { createServerSupabase } from "@/lib/supabase/server";
import type { Actor } from "@/modules/auth/server/require-role";
import { buildRecordSchema, type FieldValue } from "@/modules/form-config/field-config";
import { loadScreenConfig } from "@/modules/form-config/server/load-config";

/** Body of a series design, per the school's Configure settings (D-045). */
export async function parseSeriesBody(roles: readonly Role[], raw: unknown, partial: boolean) {
  const body = { ...((raw && typeof raw === "object" ? raw : {}) as Record<string, unknown>) };
  delete body.document_type;
  const config = await loadScreenConfig(
    await createServerSupabase(),
    screenDef("number_series") as ScreenDef,
    roles,
  );
  const parsed = buildRecordSchema(config.fields, { partial }).safeParse(body);
  if (!parsed.success) return { ok: false as const, response: validationError(parsed.error) };
  const values: Record<string, FieldValue> = { ...parsed.data };
  for (const key of ["prefix", "suffix"])
    if (key in values && values[key] === null) values[key] = "";
  return { ok: true as const, values };
}

export async function saveSeries(
  actor: Actor,
  id: string | null,
  values: Record<string, FieldValue>,
) {
  const { data, error } = await createAdminSupabase().rpc("number_series_save", {
    p_actor: actor.userId,
    p_id: id as string,
    p_values: values,
    p_ip: actor.ip,
  });
  if (error) {
    throw ruleError(error, {
      notFound: "This number series was not found.",
      forbidden: "Only the Owner or Accountant can design number series.",
    });
  }
  return data as string;
}
