import type { NextRequest } from "next/server";
import { OWNER, act } from "@/modules/results/server/route-helpers";
import { closeSchema } from "@/modules/year-end/schemas";
import { closeYear } from "@/modules/year-end/server/year-end";

export const dynamic = "force-dynamic";

/** POST /api/v1/year-end/close `{ fiscalYearId, confirm, reason }` (Owner only; typed year). */
export const POST = (request: NextRequest) =>
  act(request, OWNER, closeSchema, async (actor, body) => ({
    runId: await closeYear(actor, body),
  }));
