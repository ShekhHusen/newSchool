import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { updateAccount } from "@/modules/accounts/account-service";
import { updateAccountSchema } from "@/modules/accounts/schemas";
import { checkOptionalFields } from "@/modules/accounts/server/field-rules";
import {
  accountDeps,
  accountErrorResponse,
  requireOwner,
} from "@/modules/accounts/server/route-helpers";

export const dynamic = "force-dynamic";

/**
 * PATCH /api/v1/users/:id `{ fullName, email, phone, roles }`: the username never
 * changes. Role changes are audited with before/after.
 */
export async function PATCH(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const owner = await requireOwner(request);
  if (owner.response) return owner.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This user was not found.");
  const body = (await request.json().catch(() => null)) as Record<string, unknown> | null;
  const parsed = updateAccountSchema.safeParse(body);
  if (!parsed.success) return validationError(parsed.error);
  try {
    const optional = await checkOptionalFields(body ?? {}, ["owner"], false);
    if (!optional.result.success) return validationError(optional.result.error);
    const phoneVisible = optional.config.fields.some((f) => f.key === "phone" && f.enabled);
    await updateAccount(accountDeps, owner.actor, id.data, {
      ...parsed.data,
      // A hidden field keeps its stored value (D-045): send it back unchanged.
      phone: phoneVisible ? ((optional.result.data.phone as string | null) ?? null) : undefined,
    });
    return NextResponse.json(
      { data: { saved: true } },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
