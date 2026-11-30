import type { NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { attendanceQuerySchema } from "@/modules/portal/schemas";
import { portalRead } from "@/modules/portal/server/portal";

export const dynamic = "force-dynamic";

/** GET /api/v1/portal/attendance?studentId&bsYear&bsMonth (portal): one own child's month. */
export async function GET(request: NextRequest) {
  const query = attendanceQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  return portalRead(request, "portal_attendance", {
    p_student: query.data.studentId,
    p_bs_year: query.data.bsYear,
    p_bs_month: query.data.bsMonth,
  });
}
