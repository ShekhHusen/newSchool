import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import {
  NO_STORE,
  STUDENT_MARKERS,
  errorResponse,
  read,
  write,
} from "@/modules/attendance/server/db";
import { remarkEnabled } from "@/modules/attendance/server/remark-config";
import { hasRemark, sheetQuerySchema, studentMarksSchema } from "@/modules/attendance/schemas";

export const dynamic = "force-dynamic";

/** GET /api/v1/attendance/students?sectionId&date: the roster with marks (one section). */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request);
  if (auth.response) return auth.response;
  const query = sheetQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  try {
    const data = await read("student_attendance_sheet", {
      p_section: query.data.sectionId,
      p_date: query.data.date,
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}

/**
 * PUT /api/v1/attendance/students (O, M any past day; T own class in the edit window):
 * bulk save of one section and day; unchanged rows are kept as they are; one audit row.
 * Answers { applied, skipped, conflicts[] } (API.md §1 Offline sync).
 */
export async function PUT(request: NextRequest) {
  const auth = await requireRole(request, STUDENT_MARKERS);
  if (auth.response) return auth.response;
  const body = studentMarksSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  if (hasRemark(body.data.rows) && !(await remarkEnabled("student_attendance", auth.me.roles))) {
    return apiError("VALIDATION_ERROR", "Remark per student is switched off for this school.");
  }
  try {
    const rows = body.data.rows.map((row) => ({
      student_id: row.studentId,
      type_id: row.typeId,
      remark: row.remark ?? null,
      client_marked_at: row.clientMarkedAt ?? null,
    }));
    const common = {
      p_actor: auth.actor.userId,
      p_section: body.data.sectionId,
      p_date: body.data.date,
    };
    // With batchId: deduped and judged row by row against newer marks (T2.2b, D-101).
    const data = body.data.batchId
      ? await write("student_attendance_sync", {
          ...common,
          p_batch: body.data.batchId,
          p_rows: rows,
          p_ip: auth.actor.ip,
          p_device: body.data.deviceId ?? null,
        })
      : await write("student_attendance_save", {
          ...common,
          p_rows: rows,
          p_ip: auth.actor.ip,
          p_device: body.data.deviceId ?? null,
        });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}
