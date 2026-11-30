import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, OFFICE, errorResponse, read, write } from "@/modules/attendance/server/db";
import { remarkEnabled } from "@/modules/attendance/server/remark-config";
import { employeeMarksSchema, hasRemark, isoDate } from "@/modules/attendance/schemas";

export const dynamic = "force-dynamic";

const querySchema = z.object({ date: isoDate, q: z.string().trim().max(100).optional() });

/** GET /api/v1/attendance/employees?date&q&page&pageSize (O, M, A; paged, D-047). */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, OFFICE);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = querySchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("employee_attendance_sheet", {
      p_date: query.data.date,
      p_q: query.data.q ?? null,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}

/** PUT /api/v1/attendance/employees (O, M, A): the changed rows of one day; audited; batchId deduped. */
export async function PUT(request: NextRequest) {
  const auth = await requireRole(request, OFFICE);
  if (auth.response) return auth.response;
  const body = employeeMarksSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  if (hasRemark(body.data.rows) && !(await remarkEnabled("employee_attendance", auth.me.roles))) {
    return apiError("VALIDATION_ERROR", "Remark is switched off for this school.");
  }
  try {
    const rows = body.data.rows.map((row) => ({
      employee_id: row.employeeId,
      type_id: row.typeId,
      remark: row.remark ?? null,
      client_marked_at: row.clientMarkedAt ?? null,
    }));
    const common = {
      p_actor: auth.actor.userId,
      p_date: body.data.date,
      p_rows: rows,
      p_ip: auth.actor.ip,
    };
    const data = body.data.batchId
      ? await write("employee_attendance_sync", { ...common, p_batch: body.data.batchId })
      : await write("employee_attendance_save", common);
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}
