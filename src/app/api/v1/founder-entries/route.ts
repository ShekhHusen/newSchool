import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { founderEntriesQuerySchema } from "@/modules/founders/schemas";
import { FOUNDER_READERS } from "@/modules/founders/schemas";
import { NO_STORE, read } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** GET /api/v1/founder-entries?from&to&q&founderId&page (O, A): register, net total over the range. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, FOUNDER_READERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = founderEntriesQuerySchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("list_founder_entries", {
      p_from: query.data.from,
      p_to: query.data.to,
      p_q: query.data.q ?? null,
      p_founder: query.data.founderId ?? null,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the founder entries.");
  }
}
