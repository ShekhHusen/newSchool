import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError } from "@/lib/errors";
import { resetTwoFactor } from "@/modules/accounts/account-service";
import {
  accountDeps,
  accountErrorResponse,
  requireOwner,
} from "@/modules/accounts/server/route-helpers";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/users/:id/reset-mfa: removes another Owner's two-factor setup;
 * they enrol again at the next login (FR-9a).
 */
export async function POST(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const owner = await requireOwner(request);
  if (owner.response) return owner.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This user was not found.");
  try {
    const result = await resetTwoFactor(accountDeps, owner.actor, id.data);
    return NextResponse.json({ data: result }, { headers: { "Cache-Control": "no-store" } });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
