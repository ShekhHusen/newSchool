import type { NextRequest } from "next/server";
import { z } from "zod";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_POSTERS, MONEY_READERS } from "@/modules/money/server/money";
import { calculateSchema } from "@/modules/salary/schemas";
import { calculateDraft } from "@/modules/salary/server/salary";
import { bodyOf, fail, ok, pagedRead } from "@/modules/salary/server/routes";

export const dynamic = "force-dynamic";

/** GET /api/v1/salary/runs?page (O, M, A): salary runs, newest month first, with totals. */
export async function GET(request: NextRequest) {
  return pagedRead(request, MONEY_READERS, "list_salary_runs", z.object({}), (_query, limit, offset) => ({
    p_limit: limit,
    p_offset: offset,
  }));
}

/**
 * POST /api/v1/salary/runs (O, A): calculate or recalculate the draft of a BS month
 * from attendance with the salary engine (PRD §6.1). Refused once the month is verified.
 */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const body = await bodyOf(request, calculateSchema);
  if (body.response) return body.response;
  try {
    const data = await calculateDraft({
      actor: auth.actor.userId,
      ip: auth.actor.ip,
      bsYear: body.value.bsYear,
      bsMonth: body.value.bsMonth,
      treatUnmarkedPresent: body.value.treatUnmarkedPresent,
    });
    return ok(data, 201);
  } catch (cause) {
    return fail(cause);
  }
}
