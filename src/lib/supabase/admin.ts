import { createClient } from "@supabase/supabase-js";
import { z } from "zod";
import { getPublicEnv } from "@/lib/env";
import type { Database } from "./database.types";

/*
 * Service-role client: bypasses RLS. Server-only admin tasks (creating users,
 * seed, backups). ESLint blocks importing this file outside server folders and
 * a test proves the rule works (SECURITY.md section 6).
 */
export function createAdminSupabase() {
  if (typeof window !== "undefined") {
    throw new Error("The admin Supabase client must never run in the browser.");
  }
  const serviceRoleKey = z.string().min(1).safeParse(process.env.SUPABASE_SERVICE_ROLE_KEY);
  if (!serviceRoleKey.success) {
    throw new Error("Missing SUPABASE_SERVICE_ROLE_KEY. See .env.example.");
  }
  const env = getPublicEnv();
  return createClient<Database>(env.NEXT_PUBLIC_SUPABASE_URL, serviceRoleKey.data, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}
