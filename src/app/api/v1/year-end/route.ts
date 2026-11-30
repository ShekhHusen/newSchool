import type { NextRequest } from "next/server";
import { readWith } from "@/modules/results/server/route-helpers";
import { previewQuerySchema } from "@/modules/year-end/schemas";
import { yearEndPreview } from "@/modules/year-end/server/year-end";

export const dynamic = "force-dynamic";

/** GET /api/v1/year-end?fiscalYearId&page&pageSize (O, M): readiness, counts and the plan (paged). */
export async function GET(request: NextRequest) {
  // D-161: the guard first (readWith), then the query.
  return readWith(
    request,
    previewQuerySchema,
    (db, query, offset, limit) => yearEndPreview(db, query.fiscalYearId, offset, limit),
    "This year was not found.",
  );
}
