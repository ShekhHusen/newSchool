import { screenDef, type ScreenDef } from "@/config/form-fields";
import type { Role } from "@/lib/roles";
import { createServerSupabase } from "@/lib/supabase/server";
import { buildRecordSchema } from "@/modules/form-config/field-config";
import { loadScreenConfig } from "@/modules/form-config/server/load-config";

export const USERS_SCREEN = screenDef("users") as ScreenDef;

/**
 * Applies the school's Configure settings to the optional fields of the body (D-045):
 * a hidden field is refused, a required one must be filled. Returns the Zod result.
 */
export async function checkOptionalFields(
  body: Record<string, unknown>,
  roles: readonly Role[],
  partial: boolean,
) {
  const config = await loadScreenConfig(await createServerSupabase(), USERS_SCREEN, roles);
  const optional = config.fields.filter((field) => !field.core);
  const subset = Object.fromEntries(
    optional.filter((field) => field.key in body).map((field) => [field.key, body[field.key]]),
  );
  return { config, result: buildRecordSchema(optional, { partial }).safeParse(subset) };
}
