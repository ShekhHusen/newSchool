import type { NextRequest } from "next/server";
import { type IdContext, idOf, read } from "@/modules/results/server/route-helpers";
import { apiError } from "@/lib/errors";
import { examResults } from "@/modules/results/server/results";

export const dynamic = "force-dynamic";

/** GET /api/v1/exams/:id/results?page&pageSize (O, M): published result, or the live preview. */
export async function GET(request: NextRequest, context: IdContext) {
  const id = await idOf(context);
  if (!id) return apiError("NOT_FOUND", "This exam was not found.");
  return read(
    request,
    (db, offset, limit) => examResults(db, id, offset, limit),
    "This exam was not found.",
  );
}
