import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, hostelErrorResponse, read, write } from "@/modules/hostel/server/db";
import { BOARDING_USERS, MESS_EDITORS, menuSchema } from "@/modules/mess/schemas";

export const dynamic = "force-dynamic";

/** GET /api/v1/mess-menu (office and wardens; a plain Teacher 403): the weekly menu. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, BOARDING_USERS);
  if (auth.response) return auth.response;
  try {
    return NextResponse.json({ data: await read("mess_menu_get") }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}

/** PUT /api/v1/mess-menu `{ rows: [{ weekday, meal, items }] }` (O, M): empty items remove a meal. */
export async function PUT(request: NextRequest) {
  const auth = await requireRole(request, MESS_EDITORS);
  if (auth.response) return auth.response;
  const body = menuSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const saved = await write("mess_menu_save", {
      p_actor: auth.actor.userId,
      p_rows: body.data.rows,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { saved } }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
