import { NextResponse } from "next/server";
import { requireApiUser } from "@/modules/auth/server/guard";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/auth/heartbeat: the browser reports activity (typing, clicks) so a long
 * form does not hit the idle logout. D-161: the guard checks the session (also while the
 * password must be changed or two-factor is pending, as the middleware allowed before)
 * and moves the idle clock; nothing else happens here.
 */
export async function POST() {
  // D-161: on both of the middleware's lists.
  const guard = await requireApiUser({
    allowMustChangePassword: true,
    allowTwoFactorPending: true,
    openWhile: { twoFactor: true, passwordChange: true },
  });
  if (guard.response) return guard.response;
  return NextResponse.json({ data: { ok: true } }, { headers: { "Cache-Control": "no-store" } });
}
