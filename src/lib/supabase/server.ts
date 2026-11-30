import { createServerClient } from "@supabase/ssr";
import { cookies } from "next/headers";
import { getPublicEnv } from "@/lib/env";
import type { Database } from "./database.types";

/**
 * User-scoped Supabase client for route handlers and server components.
 * Reads the session cookie, so every query runs as the signed-in user (RLS on).
 */
export async function createServerSupabase() {
  const env = getPublicEnv();
  const cookieStore = await cookies();
  return createServerClient<Database>(
    env.NEXT_PUBLIC_SUPABASE_URL,
    env.NEXT_PUBLIC_SUPABASE_ANON_KEY,
    {
      cookies: {
        getAll: () => cookieStore.getAll(),
        setAll: (list) => {
          try {
            for (const { name, value, options } of list) cookieStore.set(name, value, options);
          } catch {
            // Called from a server component, where cookies are read-only.
            // The session refresh then happens in a route handler instead.
          }
        },
      },
    },
  );
}
