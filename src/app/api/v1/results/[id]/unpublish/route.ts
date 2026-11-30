import type { NextRequest } from "next/server";
import { OWNER, type IdContext, act, idOf } from "@/modules/results/server/route-helpers";
import { apiError } from "@/lib/errors";
import { reasonSchema } from "@/modules/results/schemas";
import { unpublish } from "@/modules/results/server/results";

export const dynamic = "force-dynamic";

/** POST /api/v1/results/:publicationId/unpublish `{ reason }` (Owner only; audited). */
export async function POST(request: NextRequest, context: IdContext) {
  const id = await idOf(context);
  if (!id) return apiError("NOT_FOUND", "This result was not found.");
  return act(request, OWNER, reasonSchema, (actor, body) => unpublish(actor, id, body.reason));
}
