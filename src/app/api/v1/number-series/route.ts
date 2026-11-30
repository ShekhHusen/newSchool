import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireRole } from "@/modules/auth/server/require-role";
import { documentTypeSchema } from "@/modules/money-setup/series";
import { MONEY_VIEWERS, MONEY_WRITERS } from "@/modules/money-setup/server/route-factory";
import { parseSeriesBody, saveSeries } from "@/modules/money-setup/server/series";

export const dynamic = "force-dynamic";
const headers = { "Cache-Control": "no-store" };

/** GET /api/v1/number-series (O, M, A): every series with next number and last used. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_VIEWERS);
  if (auth.response) return auth.response;
  const { data, error } = await (await createServerSupabase()).rpc("list_number_series");
  if (error) return apiError("INTERNAL", "Could not load the number series.");
  return NextResponse.json({ data: { rows: data ?? [] } }, { headers });
}

/** POST /api/v1/number-series `{ document_type, ...design }` (O, A); audited. */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, MONEY_WRITERS);
  if (auth.response) return auth.response;
  const raw = (await request.json().catch(() => null)) as Record<string, unknown> | null;
  const type = documentTypeSchema.safeParse(raw?.document_type);
  if (!type.success) return validationError(type.error);
  try {
    const parsed = await parseSeriesBody(auth.me.roles, raw, false);
    if (!parsed.ok) return parsed.response;
    const id = await saveSeries(auth.actor, null, { ...parsed.values, document_type: type.data });
    return NextResponse.json({ data: { id } }, { status: 201, headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
