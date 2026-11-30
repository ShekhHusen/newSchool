import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { reasonSchema } from "@/modules/money/schemas";
import {
  NO_STORE,
  moneyErrorResponse,
  notFound,
  post,
  requirePoster,
} from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/entries/:id/correct-closed `{ reason, date? }` + Idempotency-Key (Owner only):
 * an entry of a CLOSED fiscal year is corrected by its opposite lines posted as an adjustment
 * dated in the open year (default today) and linked to it (D-034, D-119). The database checks again.
 */
export async function POST(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requirePoster(request);
  if (auth.response) return auth.response;
  if (!auth.me.roles.includes("owner")) {
    return apiError("FORBIDDEN", "Only the Owner can correct an entry of a closed year.");
  }
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return notFound("entry");
  const body = reasonSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const result = await post<{ id: string; journal_entry_id: string; repeated: boolean }>(
      "correct_closed_entry",
      {
        p_actor: auth.actor.userId,
        p_entry: id.data,
        p_reason: body.data.reason,
        p_date: body.data.date ?? null,
        p_idempotency_key: auth.key,
        p_ip: auth.actor.ip,
      },
    );
    return NextResponse.json({ data: result }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
