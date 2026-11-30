import type { NextRequest } from "next/server";
import type { Role } from "@/lib/roles";
import { attendanceQuerySchema, attendanceRowsSchema } from "@/modules/results/marksheet";
import { act, readWith } from "@/modules/results/server/route-helpers";
import { attendanceEntries, saveAttendanceEntries } from "@/modules/results/server/results";

export const dynamic = "force-dynamic";
// The database lets a class teacher save own sections too; the screen is O/M.
const SAVERS: readonly Role[] = ["owner", "manager", "teacher"];

/** GET /api/v1/results/attendance?yearId&classId&examId&page&pageSize (O, M): days typed for marksheets. */
export async function GET(request: NextRequest) {
  // D-161: the guard first (readWith), then the query.
  return readWith(
    request,
    attendanceQuerySchema,
    (db, query, offset, limit) => attendanceEntries(db, query, offset, limit),
    "Not found.",
  );
}

/** PUT /api/v1/results/attendance `{ yearId, classId, examId, rows }`: working and present days. */
export const PUT = (request: NextRequest) =>
  act(request, SAVERS, attendanceRowsSchema, async (actor, body) => ({
    saved: await saveAttendanceEntries(actor, body),
  }));
