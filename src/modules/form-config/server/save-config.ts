import { createAdminSupabase } from "@/lib/supabase/admin";
import type { FieldOverride } from "../field-config";

/** Saves optional-field settings and audits them (service role; role checked by the route). */
export async function saveScreenSettings(input: {
  userId: string;
  screen: string;
  rows: FieldOverride[];
  ip: string;
}) {
  const { error } = await createAdminSupabase().rpc("save_form_field_settings", {
    p_user_id: input.userId,
    p_screen: input.screen,
    p_rows: input.rows,
    p_ip: input.ip,
  });
  if (error) throw new Error(`form config save failed: ${error.message}`);
}
