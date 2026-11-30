import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { isDevelopment } from "@/lib/dev-only";
import { apiError, validationError } from "@/lib/errors";
import { echoStore, recordEcho } from "@/modules/dev-demo/server/echo-store";

export const dynamic = "force-dynamic";

const MAX_DELAY_MS = 20_000;

const echoQuerySchema = z.object({
  /** Fail the first N attempts for this Idempotency-Key with 503. */
  failTimes: z.coerce.number().int().min(0).max(5).default(0),
  /** Always fail with 503. */
  fail: z.enum(["0", "1"]).default("0"),
  /** Wait before answering, to test timeouts. */
  delay: z.coerce.number().int().min(0).max(MAX_DELAY_MS).default(0),
});

const headers = { "Cache-Control": "no-store" };

/** GET /api/dev/echo: how many records exist (D-068). */
export async function GET() {
  if (!isDevelopment()) return apiError("NOT_FOUND", "Not found.");
  return NextResponse.json({ data: { records: echoStore().records.length } }, { headers });
}

/** POST /api/dev/echo: stores the body once per Idempotency-Key (dev only). */
export async function POST(request: NextRequest) {
  if (!isDevelopment()) return apiError("NOT_FOUND", "Not found.");
  const query = echoQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);

  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return apiError("VALIDATION_ERROR", "Send a JSON body.");
  }
  if (query.data.delay > 0) await new Promise((resolve) => setTimeout(resolve, query.data.delay));
  if (query.data.fail === "1") {
    return apiError("INTERNAL", "Simulated server failure.", undefined, 503);
  }

  const key = request.headers.get("Idempotency-Key");
  const outcome = recordEcho(echoStore(), body, key, query.data.failTimes);
  if (outcome.kind === "failed") {
    return apiError("INTERNAL", "Simulated server failure.", undefined, 503);
  }
  return NextResponse.json(
    { data: { record: outcome.record, replayed: outcome.kind === "replayed" } },
    { status: outcome.kind === "created" ? 201 : 200, headers },
  );
}
