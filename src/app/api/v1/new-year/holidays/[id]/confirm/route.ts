import type { NextRequest } from "next/server";
import { z } from "zod";
import { apiError } from "@/lib/errors";
import { confirmHoliday } from "@/modules/new-year/server/new-year";
import { MANAGERS, act, idOf, type IdContext } from "@/modules/results/server/route-helpers";

export const dynamic = "force-dynamic";

/** POST /api/v1/new-year/holidays/:id/confirm (O, M): the draft becomes an active holiday. */
export async function POST(request: NextRequest, context: IdContext) {
  const id = await idOf(context);
  if (!id) return apiError("NOT_FOUND", "This holiday was not found.");
  return act(request, MANAGERS, z.object({}), (actor) => confirmHoliday(actor, id));
}
