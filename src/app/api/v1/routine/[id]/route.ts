import type { NextRequest } from "next/server";
import { z } from "zod";
import { apiError } from "@/lib/errors";
import { MANAGERS, act, idOf, type IdContext } from "@/modules/results/server/route-helpers";
import { deleteSlot } from "@/modules/routine/server/routine";

export const dynamic = "force-dynamic";

/** DELETE /api/v1/routine/:id (O, M): remove one period; audited. */
export async function DELETE(request: NextRequest, context: IdContext) {
  const id = await idOf(context);
  if (!id) return apiError("NOT_FOUND", "This period was not found.");
  return act(request, MANAGERS, z.object({}), (actor) => deleteSlot(actor, id));
}
