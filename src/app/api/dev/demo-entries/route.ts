import { NextResponse, type NextRequest } from "next/server";
import { isDevelopment } from "@/lib/dev-only";
import { apiError, validationError } from "@/lib/errors";
import { demoListQuerySchema } from "@/modules/dev-demo/schemas";
import { listDemoEntries } from "@/modules/dev-demo/server/list-demo-entries";

export const dynamic = "force-dynamic";

/** GET /api/dev/demo-entries: dev-only demo list for T0.8a (D-066). */
export async function GET(request: NextRequest) {
  if (!isDevelopment()) return apiError("NOT_FOUND", "Not found.");
  const parsed = demoListQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!parsed.success) return validationError(parsed.error);

  try {
    const result = await listDemoEntries(parsed.data);
    const meta =
      parsed.data.mode === "offset"
        ? { page: parsed.data.page, pageSize: parsed.data.pageSize, total: result.total }
        : undefined;
    return NextResponse.json(
      {
        data: {
          rows: result.rows,
          total: result.total,
          totals: { amountPaisa: result.totalPaisa },
          nextCursor: result.nextCursor,
        },
        ...(meta ? { meta } : {}),
      },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (cause) {
    if (cause instanceof RangeError) {
      return apiError("VALIDATION_ERROR", "Some values are not valid.", [
        { path: "cursor", issue: cause.message },
      ]);
    }
    console.error("demo list failed", cause);
    return apiError("INTERNAL", "Could not load the list.");
  }
}
