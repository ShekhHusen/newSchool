import type { NextRequest } from "next/server";
import { z } from "zod";
import { validationError } from "@/lib/errors";
import { read } from "@/modules/results/server/route-helpers";
import { publishedResults } from "@/modules/results/server/results";

export const dynamic = "force-dynamic";
const query = z.object({ yearId: z.uuid().optional(), classId: z.uuid().optional() });

/** GET /api/v1/results/published?yearId&classId&page&pageSize (O, M): results that can be printed. */
export async function GET(request: NextRequest) {
  const parsed = query.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!parsed.success) return validationError(parsed.error);
  return read(
    request,
    (db, offset, limit) => publishedResults(db, parsed.data, offset, limit),
    "Not found.",
  );
}
