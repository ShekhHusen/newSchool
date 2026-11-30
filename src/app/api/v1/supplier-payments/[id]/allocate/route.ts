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
import { allocateSchema } from "@/modules/purchasing/schemas";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/** POST /api/v1/supplier-payments/:id/allocate (O, A): the on-account part to purchases. */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("payment");
  const body = allocateSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const allocated = await post<number>("allocate_supplier_payment", {
      p_actor: auth.actor.userId,
      p_payment: id,
      p_allocations: body.data.allocations.map((item) => ({
        purchase_id: item.purchaseId,
        amount_paisa: item.amount_paisa,
      })),
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { allocated_paisa: allocated } }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
