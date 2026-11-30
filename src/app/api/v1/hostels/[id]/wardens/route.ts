import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { notFound } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";
import { HOSTEL_EDITORS, wardenSchema } from "@/modules/hostel/schemas";
import { NO_STORE, hostelErrorResponse, write } from "@/modules/hostel/server/db";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/hostels/:id/wardens `{ employeeId }` or `{ userId }` (O, M): the warden reads
 * this hostel through the login linked to the employee. No new app role; audited.
 */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, HOSTEL_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("hostel");
  const body = wardenSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await write("hostel_warden_add", {
      p_actor: auth.actor.userId,
      p_hostel: id,
      p_employee: body.data.employeeId ?? null,
      p_user: body.data.userId ?? null,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
