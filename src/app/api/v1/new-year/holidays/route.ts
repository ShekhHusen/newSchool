import type { NextRequest } from "next/server";
import { z } from "zod";
import { holidayDrafts } from "@/modules/new-year/server/new-year";
import { readWith } from "@/modules/results/server/route-helpers";

export const dynamic = "force-dynamic";

/** GET /api/v1/new-year/holidays?toId&page&pageSize (O, M): copied holidays waiting for a confirm. */
export async function GET(request: NextRequest) {
  // D-161: the guard first (readWith), then the query.
  return readWith(
    request,
    z.object({ toId: z.uuid() }),
    (db, query, offset, limit) => holidayDrafts(db, query.toId, offset, limit),
    "Not found.",
  );
}
