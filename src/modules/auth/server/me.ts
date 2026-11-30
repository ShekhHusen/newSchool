import type { SupabaseClient } from "@supabase/supabase-js";
import type { Database } from "@/lib/supabase/database.types";
import { meSchema, type Me } from "../schemas";

/** The signed-in user from public.get_me(); null when signed out or inactive. */
export async function fetchMe(supabase: SupabaseClient<Database>): Promise<Me | null> {
  const { data, error } = await supabase.rpc("get_me");
  if (error) {
    // Not signed in shows up as "permission denied" for anon: treat as no user.
    if (error.code === "42501" || error.code === "PGRST301") return null;
    throw new Error(`get_me failed: ${error.message}`);
  }
  if (data === null || data === undefined) return null;
  const parsed = meSchema.safeParse(data);
  if (!parsed.success) throw new Error("get_me returned an unexpected shape.");
  return parsed.data;
}
