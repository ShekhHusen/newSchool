import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { statusChangeSchema } from "@/modules/employees/schemas";
import { setEmployeeStatus } from "@/modules/employees/server/employees";
import { EDITORS, requireEmployeeRole } from "@/modules/employees/server/route-helpers";

export const dynamic = "force-dynamic";

/** POST /api/v1/employees/:id/reactivate `{ date, reason? }` (O, M); audited. */
export async function POST(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requireEmployeeRole(request, EDITORS);
  if (auth.response) return auth.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This employee was not found.");
  const parsed = statusChangeSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    await setEmployeeStatus(auth.actor, id.data, "active", parsed.data.reason, parsed.data.date);
    return NextResponse.json(
      { data: { status: "active" } },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
