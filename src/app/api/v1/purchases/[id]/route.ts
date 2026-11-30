import { NextResponse, type NextRequest } from "next/server";
import { apiError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_READERS, NO_STORE, notFound, read } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/** GET /api/v1/purchases/:id (O, M, A): lines, payments allocated and what is unpaid. */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("purchase");
  try {
    const data = await read("get_purchase", { p_id: id });
    if (!data) return notFound("purchase");
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the purchase.");
  }
}
