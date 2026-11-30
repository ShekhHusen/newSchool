import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { HOSTEL_READERS, nightMarksSchema, nightSheetQuerySchema } from "@/modules/hostel/schemas";
import { NO_STORE, hostelErrorResponse, read, write } from "@/modules/hostel/server/db";
import { notFound } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/hostel-night?hostelId&date (Owner, Manager, the hostel's warden; others 403):
 * the night roll call sheet: allocated students with room, bed, class and the mark.
 */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, HOSTEL_READERS);
  if (auth.response) return auth.response;
  const query = nightSheetQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  try {
    const data = await read("night_roll_sheet", {
      p_hostel: query.data.hostelId,
      p_date: query.data.date,
    });
    if (!data) return notFound("hostel");
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}

/**
 * PUT /api/v1/hostel-night `{ batchId?, hostelId, date, rows[] }` (Owner, Manager any hostel;
 * a warden their own, the last 7 nights): idempotent save; with batchId (offline queue) the
 * batch is deduped and older marks never overwrite later ones. `{ applied, skipped, conflicts }`.
 */
export async function PUT(request: NextRequest) {
  const auth = await requireRole(request, HOSTEL_READERS);
  if (auth.response) return auth.response;
  const body = nightMarksSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  const rows = body.data.rows.map((row) => ({
    student_id: row.studentId,
    status: row.status,
    remark: row.remark ?? null,
    client_marked_at: row.clientMarkedAt ?? null,
  }));
  const common = {
    p_actor: auth.actor.userId,
    p_hostel: body.data.hostelId,
    p_date: body.data.date,
    p_rows: rows,
    p_ip: auth.actor.ip,
    p_device: body.data.deviceId ?? null,
  };
  try {
    const data = body.data.batchId
      ? await write("night_attendance_sync", { ...common, p_batch: body.data.batchId })
      : await write("night_attendance_save", common);
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
