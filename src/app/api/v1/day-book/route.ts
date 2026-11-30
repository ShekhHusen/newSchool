import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { todayAd } from "@/lib/dates-bs";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_READERS, NO_STORE, read } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** GET /api/v1/day-book?date (O, M, A): the Day Book of one date (PRD §8), default today. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const query = z
    .object({
      date: z
        .string()
        .regex(/^\d{4}-\d{2}-\d{2}$/)
        .optional(),
    })
    .safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  try {
    const data = await read("day_book", { p_date: query.data.date ?? todayAd() });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the Day Book.");
  }
}
