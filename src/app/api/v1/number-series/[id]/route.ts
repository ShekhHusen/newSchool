import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError } from "@/lib/errors";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_WRITERS } from "@/modules/money-setup/server/route-factory";
import { parseSeriesBody, saveSeries } from "@/modules/money-setup/server/series";

export const dynamic = "force-dynamic";

/** PATCH /api/v1/number-series/:id (O, A): raise only once used (D-048); audited. */
export async function PATCH(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requireRole(request, MONEY_WRITERS);
  if (auth.response) return auth.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This number series was not found.");
  try {
    const raw = (await request.json().catch(() => null)) as Record<string, unknown> | null;
    if (raw && "document_type" in raw) delete raw.document_type;
    const parsed = await parseSeriesBody(auth.me.roles, raw, true);
    if (!parsed.ok) return parsed.response;
    await saveSeries(auth.actor, id.data, parsed.values);
    return NextResponse.json(
      { data: { saved: true } },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
