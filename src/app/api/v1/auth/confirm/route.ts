import type { EmailOtpType } from "@supabase/supabase-js";
import { NextResponse, type NextRequest } from "next/server";
import { createServerSupabase } from "@/lib/supabase/server";
import { loginSettings, startPasswordReset } from "@/modules/auth/server/auth-db";
import { clientIp } from "@/modules/auth/server/request-info";
import { startSessionClock } from "@/modules/auth/server/session-cookies";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/auth/confirm: landing page of the password-reset email. Accepts the
 * default Supabase link (`?code=`, same browser) and the token-hash template
 * (`?token_hash=&type=recovery`, any device). On success the user must set a new
 * password before anything else opens (FR-9).
 */
export async function GET(request: NextRequest) {
  const params = request.nextUrl.searchParams;
  const supabase = await createServerSupabase();
  let userId: string | undefined;

  try {
    const tokenHash = params.get("token_hash");
    const code = params.get("code");
    if (tokenHash && params.get("type") === "recovery") {
      const { data, error } = await supabase.auth.verifyOtp({
        token_hash: tokenHash,
        type: "recovery" satisfies EmailOtpType,
      });
      if (!error) userId = data.user?.id;
    } else if (code) {
      const { data, error } = await supabase.auth.exchangeCodeForSession(code);
      if (!error) userId = data.user?.id;
    }
    if (userId) await startPasswordReset(userId, clientIp(request.headers));
  } catch (cause) {
    console.error("reset link failed", cause instanceof Error ? cause.message : cause);
    userId = undefined;
  }

  if (!userId) {
    await supabase.auth.signOut({ scope: "local" });
    return NextResponse.redirect(new URL("/login?reason=link", request.nextUrl.origin));
  }
  const response = NextResponse.redirect(new URL("/change-password", request.nextUrl.origin));
  startSessionClock(response, (await loginSettings()).session_max_hours);
  return response;
}
