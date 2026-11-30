import { NextResponse, type NextRequest } from "next/server";
import { createServerSupabase } from "@/lib/supabase/server";
import { logAuthEvent } from "@/modules/auth/server/auth-db";
import { clientIp } from "@/modules/auth/server/request-info";
import { clearSessionClock } from "@/modules/auth/server/session-cookies";

export const dynamic = "force-dynamic";

/** POST /api/v1/auth/logout: ends the session; safe to call when already signed out. */
export async function POST(request: NextRequest) {
  const supabase = await createServerSupabase();
  try {
    const { data } = await supabase.auth.getClaims();
    const userId = data?.claims?.sub;
    if (userId) await logAuthEvent(userId, "logout", clientIp(request.headers));
  } catch (cause) {
    console.error("logout audit failed", cause instanceof Error ? cause.message : cause);
  }
  await supabase.auth.signOut({ scope: "local" });
  const response = NextResponse.json(
    { data: { signedOut: true } },
    { headers: { "Cache-Control": "no-store" } },
  );
  clearSessionClock(response);
  return response;
}
