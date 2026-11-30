import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { performLogin } from "@/modules/auth/login-service";
import { loginInputSchema } from "@/modules/auth/schemas";
import {
  loginGate,
  loginSettings,
  recordLogin,
  resolveAccount,
} from "@/modules/auth/server/auth-db";
import { fetchMe } from "@/modules/auth/server/me";
import { clientIp } from "@/modules/auth/server/request-info";
import { startSessionClock } from "@/modules/auth/server/session-cookies";

export const dynamic = "force-dynamic";

const sleep = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms));

/** POST /api/v1/auth/login `{ identifier, password }` (API.md; ARCHITECTURE §19). */
export async function POST(request: NextRequest) {
  const parsed = loginInputSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);

  try {
    const supabase = await createServerSupabase();
    const settings = await loginSettings();
    const result = await performLogin(
      {
        resolve: resolveAccount,
        gate: (key, ip) => loginGate(key, ip, settings),
        record: (input) => recordLogin(input, settings),
        signIn: async (email, password) => {
          const { error } = await supabase.auth.signInWithPassword({ email, password });
          return !error;
        },
        sleep,
        now: Date.now,
      },
      { ...parsed.data, ip: clientIp(request.headers) },
    );

    if (!result.ok) {
      return result.reason === "locked" || result.reason === "wait"
        ? apiError("RATE_LIMITED", result.message)
        : apiError("UNAUTHENTICATED", result.message);
    }

    const me = await fetchMe(supabase);
    const response = NextResponse.json(
      { data: { mustChangePassword: me?.mustChangePassword ?? false } },
      { headers: { "Cache-Control": "no-store" } },
    );
    startSessionClock(response, settings.session_max_hours);
    return response;
  } catch (cause) {
    console.error("login failed", cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not sign in right now. Try again.");
  }
}
