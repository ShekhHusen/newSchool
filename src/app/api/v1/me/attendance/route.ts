import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, errorResponse, read } from "@/modules/attendance/server/db";
import { isoDate } from "@/modules/attendance/schemas";

export const dynamic = "force-dynamic";

/** GET /api/v1/me/attendance?from&to&page (everyone): own employee attendance only. */
export async function GET(request: NextRequest) {
  // D-161: /api/v1/me/* is on both of the middleware's lists (it matched "/api/v1/me" as a prefix).
  const auth = await requireRole(request, undefined, { openWhile: { twoFactor: true, passwordChange: true } });
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const range = z.object({ from: isoDate, to: isoDate }).safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!range.success) return validationError(range.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("my_attendance", {
      p_from: range.data.from,
      p_to: range.data.to,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}
