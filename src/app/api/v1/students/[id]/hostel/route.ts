import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { notFound } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";
import { HOSTEL_EDITORS, HOSTEL_READERS, allocateSchema } from "@/modules/hostel/schemas";
import { NO_STORE, hostelErrorResponse, read, write } from "@/modules/hostel/server/db";

export const dynamic = "force-dynamic";

/** GET /api/v1/students/:id/hostel (office, or the warden of the student's hostel): bed and history. */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireRole(request, HOSTEL_READERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("student");
  try {
    const data = await read("student_hostel_detail", { p_student: id });
    if (!data) return notFound("student");
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}

/**
 * POST /api/v1/students/:id/hostel `{ bedId, startDate, feeBsYear, feeBsMonth, confirmGender? }`
 * (O, M): allocate or move. 409 BED_TAKEN when the bed is taken (also by a race), 409
 * GENDER_MISMATCH until confirmed. Writes the Hostel fee plan line; audited.
 */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, HOSTEL_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("student");
  const body = allocateSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await write("hostel_allocate", {
      p_actor: auth.actor.userId,
      p_student: id,
      p_bed: body.data.bedId,
      p_start_date: body.data.startDate,
      p_fee_bs_year: body.data.feeBsYear,
      p_fee_bs_month: body.data.feeBsMonth,
      p_confirm_gender: body.data.confirmGender ?? false,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
