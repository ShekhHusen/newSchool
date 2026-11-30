import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { isoDate } from "@/modules/attendance/schemas";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, hostelErrorResponse, read, write } from "@/modules/hostel/server/db";
import { PARALLEL_READERS, PARALLEL_WRITERS, figureSchema } from "@/modules/parallel-run/schemas";

export const dynamic = "force-dynamic";

/** GET /api/v1/parallel-run?day= (Owner, Manager, Accountant): old vs SchoolFlow for one day. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, PARALLEL_READERS);
  if (auth.response) return auth.response;
  const day = isoDate.safeParse(request.nextUrl.searchParams.get("day"));
  if (!day.success) return apiError("VALIDATION_ERROR", "Choose a day.", [{ path: "day", issue: "required" }]);
  try {
    return NextResponse.json({ data: await read("parallel_run_day", { p_day: day.data }) }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}

/** PUT /api/v1/parallel-run `{ day, key, value, note? }` (Owner, Accountant): one old figure; empty removes. */
export async function PUT(request: NextRequest) {
  const auth = await requireRole(request, PARALLEL_WRITERS);
  if (auth.response) return auth.response;
  const body = figureSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    await write("parallel_run_set", {
      p_actor: auth.actor.userId,
      p_day: body.data.day,
      p_key: body.data.key,
      p_amount: body.data.amount,
      p_note: body.data.note || null,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { saved: true } }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
