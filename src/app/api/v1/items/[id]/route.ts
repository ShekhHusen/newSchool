import { NextResponse, type NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { toItemValues } from "@/modules/inventory/schemas";
import {
  MONEY_POSTERS,
  NO_STORE,
  moneyErrorResponse,
  notFound,
  post,
} from "@/modules/money/server/money";
import { configuredValues } from "@/modules/purchasing/server/configured";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/** PATCH /api/v1/items/:id (O, A): only the sent fields; audited. */
export async function PATCH(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("item");
  const body = await configuredValues(
    "items",
    auth.me.roles,
    await request.json().catch(() => null),
    true,
  );
  if (body.response) return body.response;
  try {
    await post("item_save", {
      p_actor: auth.actor.userId,
      p_id: id,
      p_values: toItemValues(body.values),
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { saved: true } }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}

/** DELETE /api/v1/items/:id (O, A): only an item never used; else 409 IN_USE (archive it). */
export async function DELETE(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("item");
  try {
    await post("item_delete", {
      p_actor: auth.actor.userId,
      p_kind: "item",
      p_id: id,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { deleted: true } }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
