import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, errorResponse, read } from "@/modules/attendance/server/db";
import { csvResponse, readAllPages } from "@/modules/attendance/server/report-routes";
import { classesCsv, classesQuerySchema, type ClassRow } from "@/modules/attendance/reports";

export const dynamic = "force-dynamic";

/** GET /api/v1/attendance/reports/classes?from&to&page[&format=csv]: class-wise report. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = classesQuerySchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  const args = { p_from: query.data.from, p_to: query.data.to };
  try {
    if (query.data.format === "csv") {
      const rows = await readAllPages<ClassRow>("class_attendance_report", args);
      return csvResponse(`class-attendance-${query.data.from}-${query.data.to}`, classesCsv(rows));
    }
    const data = await read("class_attendance_report", {
      ...args,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}
