import { NextResponse, type NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import {
  MONEY_POSTERS,
  NO_STORE,
  moneyErrorResponse,
  notFound,
  post,
} from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/** DELETE /api/v1/attachments/:id (O, A): hides the file from the record; audited. */
export async function DELETE(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("file");
  try {
    await post("attachment_remove", { p_actor: auth.actor.userId, p_id: id, p_ip: auth.actor.ip });
    return NextResponse.json({ data: { removed: true } }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
