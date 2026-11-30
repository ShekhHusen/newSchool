import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError } from "@/lib/errors";
import { unlockAccount } from "@/modules/accounts/account-service";
import {
  accountDeps,
  accountErrorResponse,
  requireOwner,
} from "@/modules/accounts/server/route-helpers";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/users/:id/unlock: ends a login lock at once (D-073).
 */
export async function POST(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const owner = await requireOwner(request);
  if (owner.response) return owner.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This user was not found.");
  try {
    const result = await unlockAccount(accountDeps, owner.actor, id.data);
    return NextResponse.json({ data: result }, { headers: { "Cache-Control": "no-store" } });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
