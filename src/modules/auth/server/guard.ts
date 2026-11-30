import type { NextResponse } from "next/server";
import { resolveSettings } from "@/config/settings";
import { apiError } from "@/lib/errors";
import { timed } from "@/lib/perf/request-timing";
import { createServerSupabase } from "@/lib/supabase/server";
import { decideApiGuard, type GuardOptions } from "../api-guard-decision";
import type { Me } from "../schemas";
import { sessionState } from "../session-limits";
import { fetchMe } from "./me";
import { clearSessionClockCookies, readRequestSession, touchIdleClock } from "./request-state";

export type GuardResult = { me: Me; response?: never } | { me?: never; response: NextResponse };

/**
 * Route-handler guard (SECURITY §3; D-161: the only get_me() of an API request, the
 * middleware no longer calls it on /api/*). One get_me(), then the session limits with
 * the school's settings, two-factor (aal2), the forced password change and the roles
 * (`decideApiGuard`). 401 ends the session (sign out, session cookies deleted) like the
 * middleware did; the idle clock moves exactly where the middleware moved it. RLS and the
 * database functions still decide every read and write.
 */
export async function requireApiUser(options: GuardOptions = {}): Promise<GuardResult> {
  const supabase = await createServerSupabase();
  // Speed measuring: one "guard.get_me" step when PERF_TIMING=1 (no change otherwise).
  const me = await timed("guard.get_me", () => fetchMe(supabase));
  const request = await readRequestSession();
  const settings = resolveSettings(me?.settings);
  const now = Date.now();
  const session = sessionState(request.startedAt, request.lastSeenAt, now, {
    sessionHours: settings.session_max_hours,
    idleMinutes: settings.session_idle_minutes,
  });
  const decision = decideApiGuard({ me, session, options, prefetch: request.prefetch });

  if (decision.touch) await touchIdleClock(now, settings.session_max_hours);
  if (decision.kind === "ok" && me) return { me };
  if (decision.kind === "deny" && decision.endSession) {
    try {
      await supabase.auth.signOut({ scope: "local" });
    } catch {
      // The answer is 401 anyway; the cookies below still end the session clock.
    }
    await clearSessionClockCookies();
  }
  const denied = decision.kind === "deny" ? decision : null;
  return {
    response: apiError(denied?.code ?? "UNAUTHENTICATED", denied?.message ?? "Your session has ended. Sign in again."),
  };
}
