import { NextResponse, type NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, errorResponse, read } from "@/modules/attendance/server/db";
import type { OfflinePack } from "@/modules/attendance/schemas";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/me/offline-pack (everyone): the sections the user is class teacher of
 * today, their students (id, roll, name) and the student attendance types (T2.2b).
 * Never another class, never money data.
 */
export async function GET(request: NextRequest) {
  // D-161: /api/v1/me/* is on both of the middleware's lists (it matched "/api/v1/me" as a prefix).
  const auth = await requireRole(request, undefined, { openWhile: { twoFactor: true, passwordChange: true } });
  if (auth.response) return auth.response;
  try {
    const data = await read<OfflinePack>("my_offline_pack");
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}
