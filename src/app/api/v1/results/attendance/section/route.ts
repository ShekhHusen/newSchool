import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import type { Role } from "@/lib/roles";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { sectionAttendanceQuerySchema } from "@/modules/results/marksheet";
import { headers } from "@/modules/results/server/route-helpers";
import { sectionAttendance } from "@/modules/results/server/results";

export const dynamic = "force-dynamic";
const READERS: readonly Role[] = ["owner", "manager", "teacher"];

/**
 * GET /api/v1/results/attendance/section?yearId&sectionId&examId&page&pageSize (C4):
 * one section's working and present days for the marksheet. Owner and Manager any
 * section; a Teacher only a section they are class teacher of (the database checks it).
 */
export async function GET(request: NextRequest) {
  const auth = await requireEmployeeRole(request, READERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const paging = offsetQuerySchema.safeParse(params);
  const query = sectionAttendanceQuerySchema.safeParse(params);
  if (!paging.success) return validationError(paging.error);
  if (!query.success) return validationError(query.error);
  try {
    const data = await sectionAttendance(
      await createServerSupabase(),
      query.data,
      offsetFor(paging.data.page, paging.data.pageSize),
      paging.data.pageSize,
    );
    if (!data)
      return apiError("FORBIDDEN", "Only the class teacher of this section can enter these days.");
    return NextResponse.json({ data }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
