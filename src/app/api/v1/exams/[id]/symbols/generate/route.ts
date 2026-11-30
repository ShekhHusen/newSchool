import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { MANAGERS } from "@/modules/academics/server/route-factory";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { symbolGenerateSchema } from "@/modules/exams/numbers";
import { generateSymbols } from "@/modules/exams/server/numbers";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/exams/:id/symbols/generate `{ mode: "missing" | "all" }` (O, M; draft exams):
 * builds numbers from the saved symbol pattern. "all" keeps numbers typed by hand.
 */
export async function POST(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This exam was not found.");
  const parsed = symbolGenerateSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    const data = await generateSymbols(auth.actor, id.data, parsed.data.mode);
    return NextResponse.json({ data }, { headers: { "Cache-Control": "no-store" } });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
