import { NextResponse, type NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, smsErrorResponse, write } from "@/modules/sms/server/db";

export const dynamic = "force-dynamic";

/** POST /api/v1/portal-settings/revoke (Owner): signs every portal user out now; audited. */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, ["owner"]);
  if (auth.response) return auth.response;
  try {
    const revoked = await write<number>("portal_revoke_all", {
      p_actor: auth.actor.userId,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { revoked } }, { headers: NO_STORE });
  } catch (cause) {
    return smsErrorResponse(cause);
  }
}
