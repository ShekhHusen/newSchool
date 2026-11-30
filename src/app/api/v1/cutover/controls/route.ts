import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { CUTOVER_USERS, controlSchema } from "@/modules/cutover/schemas";
import { NO_STORE, hostelErrorResponse, write } from "@/modules/hostel/server/db";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/cutover/controls `{ key, value, note? }` (Owner, Accountant): the old system's
 * figure for one check (rupees, or the last number of a series); empty value removes it.
 */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, CUTOVER_USERS);
  if (auth.response) return auth.response;
  const body = controlSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    await write("cutover_control_set", {
      p_actor: auth.actor.userId,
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
