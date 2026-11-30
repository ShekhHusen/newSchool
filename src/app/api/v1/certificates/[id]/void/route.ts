import type { NextRequest } from "next/server";
import { apiError } from "@/lib/errors";
import { voidSchema } from "@/modules/certificates/schemas";
import { voidCertificate } from "@/modules/certificates/server/certificates";
import { OWNER, act, idOf, type IdContext } from "@/modules/results/server/route-helpers";

export const dynamic = "force-dynamic";

/** POST /api/v1/certificates/:id/void `{ reason }` (Owner): the number stays used. */
export async function POST(request: NextRequest, context: IdContext) {
  const id = await idOf(context);
  if (!id) return apiError("NOT_FOUND", "This certificate was not found.");
  return act(request, OWNER, voidSchema, (actor, body) => voidCertificate(actor, id, body.reason));
}
