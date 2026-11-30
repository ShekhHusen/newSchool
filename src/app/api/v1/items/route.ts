import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { itemListSchema, toItemValues } from "@/modules/inventory/schemas";
import {
  MONEY_POSTERS,
  MONEY_READERS,
  NO_STORE,
  moneyErrorResponse,
  post,
  read,
} from "@/modules/money/server/money";
import { configuredValues } from "@/modules/purchasing/server/configured";

export const dynamic = "force-dynamic";

/** GET /api/v1/items?q&category&archived&page (O, M, A): paged, with stock per item. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const filters = itemListSchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!filters.success) return validationError(filters.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("list_items", {
      p_q: filters.data.q ?? null,
      p_category: filters.data.category ?? null,
      p_include_archived: filters.data.archived === "1",
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the items.");
  }
}

/** POST /api/v1/items (O, A): new item; without sizes it gets one "Standard" size. */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const body = await configuredValues(
    "items",
    auth.me.roles,
    await request.json().catch(() => null),
    false,
  );
  if (body.response) return body.response;
  try {
    const id = await post<string>("item_save", {
      p_actor: auth.actor.userId,
      p_id: null,
      p_values: toItemValues(body.values),
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { id } }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
