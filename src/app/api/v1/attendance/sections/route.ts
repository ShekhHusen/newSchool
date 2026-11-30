import { NextResponse, type NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, errorResponse, read } from "@/modules/attendance/server/db";

export const dynamic = "force-dynamic";

/** GET /api/v1/attendance/sections: office all sections; a Teacher the classes they teach. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request);
  if (auth.response) return auth.response;
  try {
    const rows = await read("attendance_sections");
    return NextResponse.json({ data: { rows: rows ?? [] } }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}
