import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { toItemValues } from "@/modules/inventory/schemas";
import {
  MONEY_POSTERS,
  MONEY_READERS,
  NO_STORE,
  moneyErrorResponse,
  notFound,
  post,
  read,
} from "@/modules/money/server/money";
import { configuredValues } from "@/modules/purchasing/server/configured";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/** GET /api/v1/items/:id/variants?page (O, M, A): the item's sizes with stock. */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("item");
  const paging = offsetQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("list_variants", {
      p_item: id,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the sizes.");
  }
}

/** POST /api/v1/items/:id/variants (O, A): a new size for an item that has sizes. */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("item");
  const body = await configuredValues(
    "item_variants",
    auth.me.roles,
    await request.json().catch(() => null),
    false,
  );
  if (body.response) return body.response;
  try {
    const variant = await post<string>("variant_save", {
      p_actor: auth.actor.userId,
      p_id: null,
      p_item: id,
      p_values: toItemValues(body.values),
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { id: variant } }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
