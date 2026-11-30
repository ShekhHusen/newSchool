import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, errorResponse, read } from "@/modules/attendance/server/db";

export const dynamic = "force-dynamic";

/** GET /api/v1/leave/students?q (office all; Teacher own class-teacher sections; max 20). */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request);
  if (auth.response) return auth.response;
  const query = z
    .object({ q: z.string().trim().max(100).default("") })
    .safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  try {
    const rows = await read("leave_student_lookup", { p_q: query.data.q || null });
    return NextResponse.json({ data: { rows: rows ?? [] } }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}
