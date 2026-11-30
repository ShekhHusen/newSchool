import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_READERS, NO_STORE, read } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** GET /api/v1/trial-balance?asOf (O, M, A): accounts with debit, credit and totals. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const query = z
    .object({
      asOf: z
        .string()
        .regex(/^\d{4}-\d{2}-\d{2}$/)
        .optional(),
    })
    .safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  try {
    return NextResponse.json(
      { data: await read("trial_balance", { p_as_of: query.data.asOf ?? null }) },
      { headers: NO_STORE },
    );
  } catch {
    return apiError("INTERNAL", "Could not load the trial balance.");
  }
}
