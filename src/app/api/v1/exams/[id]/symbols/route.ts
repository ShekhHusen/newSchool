import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { MANAGERS } from "@/modules/academics/server/route-factory";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { createServerSupabase } from "@/lib/supabase/server";
import { symbolListQuerySchema, symbolSetSchema } from "@/modules/exams/numbers";
import { listSymbols, setSymbol } from "@/modules/exams/server/numbers";

export const dynamic = "force-dynamic";
const headers = { "Cache-Control": "no-store" };
type Context = { params: Promise<{ id: string }> };

/** GET /api/v1/exams/:id/symbols?sectionId&page&pageSize (O, M; paged). */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This exam was not found.");
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const paging = offsetQuerySchema.safeParse(params);
  const filters = symbolListQuerySchema.safeParse(params);
  if (!paging.success) return validationError(paging.error);
  if (!filters.success) return validationError(filters.error);
  try {
    const data = await listSymbols(await createServerSupabase(), id.data, {
      ...filters.data,
      offset: offsetFor(paging.data.page, paging.data.pageSize),
      limit: paging.data.pageSize,
    });
    if (!data) return apiError("NOT_FOUND", "This exam was not found.");
    return NextResponse.json({ data }, { headers });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the symbol numbers.");
  }
}

/**
 * PUT /api/v1/exams/:id/symbols `{ studentId, symbolNo, reason }`: by hand. Draft exam: O, M.
 * Open exam (locked): Owner only, with a reason; audited (checked in the database).
 */
export async function PUT(request: NextRequest, context: Context) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This exam was not found.");
  const parsed = symbolSetSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    await setSymbol(auth.actor, id.data, parsed.data);
    return NextResponse.json({ data: { saved: true } }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
