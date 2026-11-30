import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_READERS, NO_STORE, read } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** GET /api/v1/dues/runs?page&pageSize (O, M, A): dues runs, newest first. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const paging = offsetQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("list_dues_runs", {
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the dues runs.");
  }
}
