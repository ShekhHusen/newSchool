import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { adToBs } from "@/lib/dates-bs";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, errorResponse, read } from "@/modules/attendance/server/db";
import { csvResponse, readAllPages } from "@/modules/attendance/server/report-routes";
import {
  registerCsv,
  registerQuerySchema,
  type Register,
  type RegisterRow,
} from "@/modules/attendance/reports";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/attendance/register?kind&sectionId&from&to&page[&format=csv]: monthly
 * register (students: office or a Teacher of the class; staff: office). Paged; CSV in chunks.
 */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = registerQuerySchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  const args = {
    p_kind: query.data.kind,
    p_section: query.data.sectionId ?? null,
    p_from: query.data.from,
    p_to: query.data.to,
  };
  try {
    if (query.data.format === "csv") {
      const first = await read<Register>("attendance_register", { ...args, p_limit: 1 });
      const rows = await readAllPages<RegisterRow>("attendance_register", args);
      const dayLabel = (ad: string) => String(Number(adToBs(ad).slice(8, 10)));
      return csvResponse(
        `attendance-register-${query.data.from}`,
        registerCsv({ days: first.days, rows }, dayLabel),
      );
    }
    const data = await read("attendance_register", {
      ...args,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}
