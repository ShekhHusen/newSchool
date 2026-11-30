import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, errorResponse, read } from "@/modules/attendance/server/db";
import { csvResponse, readAllPages } from "@/modules/attendance/server/report-routes";
import { summaryCsv, summaryQuerySchema, type SummaryRow } from "@/modules/attendance/reports";

export const dynamic = "force-dynamic";

/** GET /api/v1/attendance/reports/summary?kind&from&to&sectionId&page[&format=csv]. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = summaryQuerySchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  const args = {
    p_kind: query.data.kind,
    p_from: query.data.from,
    p_to: query.data.to,
    p_class: null,
    p_section: query.data.sectionId ?? null,
  };
  try {
    if (query.data.format === "csv") {
      const rows = await readAllPages<SummaryRow>("attendance_summary", args);
      return csvResponse(`attendance-report-${query.data.from}-${query.data.to}`, summaryCsv(rows));
    }
    const data = await read("attendance_summary", {
      ...args,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}
