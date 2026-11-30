import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { notFound } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";
import { HOSTEL_EDITORS, HOSTEL_READERS, bedAddSchema } from "@/modules/hostel/schemas";
import { NO_STORE, hostelErrorResponse, read, write } from "@/modules/hostel/server/db";

export const dynamic = "force-dynamic";

/** GET /api/v1/hostel-rooms/:id/beds (office, the hostel's warden): beds with who is on them. */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireRole(request, HOSTEL_READERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("room");
  try {
    const data = await read<{ rows: unknown[] }>("hostel_beds_list", { p_room: id });
    if (!data) return notFound("room");
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}

/** POST /api/v1/hostel-rooms/:id/beds `{ bedNo? }` (O, M): one more bed (over the capacity warns). */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, HOSTEL_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("room");
  const body = bedAddSchema.safeParse(await request.json().catch(() => ({})));
  if (!body.success) return validationError(body.error);
  try {
    const bedId = await write<string>("hostel_bed_add", {
      p_actor: auth.actor.userId,
      p_room: id,
      p_bed_no: body.data.bedNo || null,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { id: bedId } }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
