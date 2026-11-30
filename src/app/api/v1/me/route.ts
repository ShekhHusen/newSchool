import { NextResponse } from "next/server";
import { requireApiUser } from "@/modules/auth/server/guard";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/me: profile, roles, school, current years and `mustChangePassword`.
 * Own classes are added by T1.6 (class teachers).
 */
export async function GET() {
  // D-161: /api/v1/me is on both of the middleware's lists.
  const guard = await requireApiUser({ allowMustChangePassword: true, openWhile: { twoFactor: true, passwordChange: true } });
  if (guard.response) return guard.response;
  return NextResponse.json({ data: guard.me }, { headers: { "Cache-Control": "no-store" } });
}
