import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { decideSchema } from "@/modules/money/schemas";
import { NO_STORE, moneyErrorResponse, notFound, post } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/** POST /api/v1/correction-requests/:id/decide `{ approve, note }` (Owner): approve runs it as the Owner. */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, ["owner"]);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("request");
  const body = decideSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await post("decide_correction", {
      p_actor: auth.actor.userId,
      p_request: id,
      p_approve: body.data.approve,
      p_note: body.data.note,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
