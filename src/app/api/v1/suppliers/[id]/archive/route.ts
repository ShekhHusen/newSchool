import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import {
  MONEY_POSTERS,
  NO_STORE,
  moneyErrorResponse,
  notFound,
  post,
} from "@/modules/money/server/money";
import { activeSchema } from "@/modules/purchasing/schemas";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/** POST /api/v1/suppliers/:id/archive `{ active }` (O, A): archive or restore; audited. */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("supplier");
  const body = activeSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    await post("supplier_set_active", {
      p_actor: auth.actor.userId,
      p_id: id,
      p_active: body.data.active,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { active: body.data.active } }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
