import type { SupabaseClient } from "@supabase/supabase-js";
import { resolveSettings, type Settings } from "@/config/settings";
import { createAdminSupabase } from "@/lib/supabase/admin";
import type { Database } from "@/lib/supabase/database.types";
import { toAccountError } from "@/modules/accounts/server/accounts-db";

/** The caller's school settings in force on `on` (default today), with defaults filled in. */
export async function getSettings(
  supabase: SupabaseClient<Database>,
  on?: string,
): Promise<{ values: Settings; stored: Record<string, unknown> }> {
  const { data, error } = await supabase.rpc("my_settings", { p_on: on ?? null });
  if (error) throw new Error(`settings read failed: ${error.message}`);
  const stored = (data ?? {}) as Record<string, unknown>;
  return { values: resolveSettings(stored), stored };
}

export async function saveSettings(
  actor: { userId: string; ip: string },
  changes: { key: string; value: unknown }[],
): Promise<number> {
  const { data, error } = await createAdminSupabase().rpc("save_settings", {
    p_actor: actor.userId,
    p_changes: changes as never,
    p_ip: actor.ip,
  });
  if (error) throw toAccountError(error);
  return Number(data ?? 0);
}
