import type { NextRequest } from "next/server";
import { readWith } from "@/modules/results/server/route-helpers";
import { yearQuerySchema } from "@/modules/results/schemas";
import { yearResults } from "@/modules/results/server/results";

export const dynamic = "force-dynamic";

/** GET /api/v1/results/yearly?yearId&classId&page&pageSize (O, M): yearly result or preview. */
export async function GET(request: NextRequest) {
  // D-161: the guard first (readWith), then the query.
  return readWith(
    request,
    yearQuerySchema,
    (db, query, offset, limit) => yearResults(db, query, offset, limit),
    "This class was not found.",
  );
}
