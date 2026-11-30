import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, hostelErrorResponse, write } from "@/modules/hostel/server/db";
import { BOARDING_USERS, laundryCloseSchema } from "@/modules/mess/schemas";
import { notFound } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/laundry/:id `{ action: "return", returnedOn, count, issue? }` or
 * `{ action: "cancel", reason }` (O, M, the hostel's warden): fewer items back needs a note.
 */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, BOARDING_USERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("laundry entry");
  const body = laundryCloseSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  const input = body.data;
  try {
    await write("laundry_close", {
      p_actor: auth.actor.userId,
      p_id: id,
      p_action: input.action,
      p_date: input.action === "return" ? input.returnedOn : null,
      p_count: input.action === "return" ? input.count : null,
      p_text: input.action === "return" ? (input.issue ?? null) : input.reason,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { saved: true } }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
