import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { linkLoginSchema } from "@/modules/employees/schemas";
import { linkLogin } from "@/modules/employees/server/employees";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";

export const dynamic = "force-dynamic";

/** PUT /api/v1/employees/:id/login `{ userId | null }`: link or unlink a login (Owner only). */
export async function PUT(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requireEmployeeRole(request, ["owner"]);
  if (auth.response) return auth.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This employee was not found.");
  const parsed = linkLoginSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    await linkLogin(auth.actor, id.data, parsed.data.userId);
    return NextResponse.json(
      { data: { saved: true } },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
