import type { NextRequest } from "next/server";
import { z } from "zod";
import { MANAGERS, type IdContext, act, idOf } from "@/modules/results/server/route-helpers";
import { apiError } from "@/lib/errors";
import { publishExam } from "@/modules/results/server/results";

export const dynamic = "force-dynamic";

/** POST /api/v1/exams/:id/results/publish (O, M): every sheet verified; stores and locks. */
export async function POST(request: NextRequest, context: IdContext) {
  const id = await idOf(context);
  if (!id) return apiError("NOT_FOUND", "This exam was not found.");
  return act(request, MANAGERS, z.object({}), async (actor) => ({
    publicationId: await publishExam(actor, id),
  }));
}
