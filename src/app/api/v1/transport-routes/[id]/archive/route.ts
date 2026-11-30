import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, moneyErrorResponse, notFound } from "@/modules/money/server/money";
import { activeSchema } from "@/modules/purchasing/schemas";
import { idOf, type Context } from "@/modules/purchasing/server/routes";
import { TRANSPORT_EDITORS } from "@/modules/transport/schemas";
import { write } from "@/modules/transport/server/db";

export const dynamic = "force-dynamic";

/** POST archive `{ active }` (O, M): an archived route takes no new students; audited. */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, TRANSPORT_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("route");
  const body = activeSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    await write("transport_set_active", {
      p_actor: auth.actor.userId,
      p_kind: "route",
      p_id: id,
      p_active: body.data.active,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { active: body.data.active } }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
