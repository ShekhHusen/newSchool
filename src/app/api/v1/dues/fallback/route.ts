import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { duesFallbackQuerySchema, type DuesFallback } from "@/modules/money/schemas";
import { MONEY_POSTERS, NO_STORE, read } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/dues/fallback?bsYear&bsMonth&classIds=a,b (O, A): which of the chosen classes
 * have no fee line this year and would be billed from last year's lines (D-039, D-162).
 * Shown in the dues confirmation; the run itself decides the same way.
 */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const query = duesFallbackQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  try {
    const data = await read<DuesFallback>("dues_run_fallback", {
      p_bs_year: query.data.bsYear,
      p_bs_month: query.data.bsMonth,
      p_class_ids: query.data.classIds,
    });
    return NextResponse.json(
      { data: data ?? { from_year: null, classes: [] } },
      { headers: NO_STORE },
    );
  } catch {
    return apiError("INTERNAL", "Could not check last year's fees.");
  }
}
