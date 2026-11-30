import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { HEALTH_STAFF_ADMINS, staffAddSchema } from "@/modules/health/schemas";
import { NO_STORE, hostelErrorResponse, read, write } from "@/modules/hostel/server/db";

export const dynamic = "force-dynamic";

/** GET /api/v1/health-staff (Owner): the users named as health room staff. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, HEALTH_STAFF_ADMINS);
  if (auth.response) return auth.response;
  try {
    return NextResponse.json({ data: await read("health_staff_list") }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}

/** POST /api/v1/health-staff `{ userId }` (Owner): name a user; audited. */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, HEALTH_STAFF_ADMINS);
  if (auth.response) return auth.response;
  const body = staffAddSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const id = await write<string>("health_staff_add", {
      p_actor: auth.actor.userId,
      p_user: body.data.userId,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { id } }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
