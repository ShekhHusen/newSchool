import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { rangeSchema } from "@/modules/money/schemas";
import { MONEY_READERS, NO_STORE, read } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** GET /api/v1/entries?from&to&q&page (O, M, A): posted entries by document no., #entry no. or narration. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const range = rangeSchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!range.success) return validationError(range.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("list_entries", {
      p_from: range.data.from,
      p_to: range.data.to,
      p_q: range.data.q ?? null,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the entries.");
  }
}
