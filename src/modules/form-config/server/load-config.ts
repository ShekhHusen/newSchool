import type { SupabaseClient } from "@supabase/supabase-js";
import { canConfigureScreen, type ScreenDef } from "@/config/form-fields";
import type { Role } from "@/lib/roles";
import type { Database } from "@/lib/supabase/database.types";
import { mergeFields, type ScreenConfig } from "../field-config";

/**
 * The screen's fields after the school's settings. Reads form_field_settings with the
 * caller's own client, so RLS limits it to the caller's school.
 */
export async function loadScreenConfig(
  supabase: SupabaseClient<Database>,
  screen: ScreenDef,
  roles: readonly Role[],
): Promise<ScreenConfig> {
  const { data, error } = await supabase
    .from("form_field_settings")
    .select("field_key, enabled, required")
    .eq("screen", screen.key);
  if (error) throw new Error(`form config read failed: ${error.message}`);
  const overrides = (data ?? []).map((row) => ({
    key: row.field_key,
    enabled: row.enabled,
    required: row.required,
  }));
  return {
    screen: screen.key,
    label: screen.label,
    canConfigure: canConfigureScreen(screen, roles),
    fields: mergeFields(screen, overrides),
  };
}
