import { NextResponse, type NextRequest } from "next/server";
import { apiError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_READERS, NO_STORE, read } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** GET /api/v1/item-variants/lookup?q&all (O, M, A): async item search (max 20) with stock and prices. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const q = (request.nextUrl.searchParams.get("q") ?? "").trim().slice(0, 100);
  try {
    const rows = await read<unknown[]>("variant_lookup", {
      p_q: q || null,
      p_include_inactive: request.nextUrl.searchParams.get("all") === "1",
    });
    return NextResponse.json({ data: { rows: rows ?? [] } }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not search the items.");
  }
}
