import { NextResponse, type NextRequest } from "next/server";
import { isDevelopment } from "@/lib/dev-only";
import { apiError, validationError } from "@/lib/errors";
import { demoLookupQuerySchema } from "@/modules/dev-demo/schemas";
import { lookupDemoParties } from "@/modules/dev-demo/server/list-demo-entries";

export const dynamic = "force-dynamic";

/** GET /api/dev/demo-parties?q=: async select source, at most 20 rows (D-047, D-066). */
export async function GET(request: NextRequest) {
  if (!isDevelopment()) return apiError("NOT_FOUND", "Not found.");
  const parsed = demoLookupQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!parsed.success) return validationError(parsed.error);
  try {
    const rows = await lookupDemoParties(parsed.data.q);
    return NextResponse.json({ data: { rows } }, { headers: { "Cache-Control": "no-store" } });
  } catch (cause) {
    console.error("demo lookup failed", cause);
    return apiError("INTERNAL", "Could not search.");
  }
}
