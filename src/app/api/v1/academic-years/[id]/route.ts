import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { accountErrorResponse, requireOwner } from "@/modules/accounts/server/route-helpers";
import { renameYearSchema } from "@/modules/organization/schemas";
import { renameYear } from "@/modules/organization/server/years";

export const dynamic = "force-dynamic";

/** PATCH /api/v1/academic-years/:id `{ label }`: the Owner edits the year label (FR-83). */
export async function PATCH(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const owner = await requireOwner(request);
  if (owner.response) return owner.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This year was not found.");
  const parsed = renameYearSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    await renameYear(owner.actor, "academic", id.data, parsed.data.label);
    return NextResponse.json(
      { data: { saved: true } },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
