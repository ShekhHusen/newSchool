import { NextResponse, type NextRequest } from "next/server";
import { requireFounderWriter } from "@/modules/founders/server/routes";
import { NO_STORE, moneyErrorResponse, notFound, post } from "@/modules/money/server/money";
import { configuredValues } from "@/modules/purchasing/server/configured";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/** PATCH /api/v1/founders/:id (Owner): only the sent fields; audited with before/after. */
export async function PATCH(request: NextRequest, context: Context) {
  const auth = await requireFounderWriter(request);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("founder");
  const body = await configuredValues(
    "founders",
    auth.me.roles,
    await request.json().catch(() => null),
    true,
  );
  if (body.response) return body.response;
  try {
    await post("founder_save", {
      p_actor: auth.actor.userId,
      p_id: id,
      p_values: body.values,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { saved: true } }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}

/** DELETE /api/v1/founders/:id (Owner): only a founder never used; else 409 IN_USE (archive). */
export async function DELETE(request: NextRequest, context: Context) {
  const auth = await requireFounderWriter(request);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("founder");
  try {
    await post("founder_delete", { p_actor: auth.actor.userId, p_id: id, p_ip: auth.actor.ip });
    return NextResponse.json({ data: { deleted: true } }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
