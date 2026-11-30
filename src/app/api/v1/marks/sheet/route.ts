import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import type { Role } from "@/lib/roles";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { createServerSupabase } from "@/lib/supabase/server";
import { marksSaveSchema, sheetQuerySchema } from "@/modules/marks/schemas";
import { getSheet, saveMarks } from "@/modules/marks/server/marks";

export const dynamic = "force-dynamic";
const ROLES: readonly Role[] = ["owner", "manager", "teacher"];
const headers = { "Cache-Control": "no-store" };

/** GET /api/v1/marks/sheet?examSubjectId&sectionId&page&pageSize (scope checked in the DB). */
export async function GET(request: NextRequest) {
  const auth = await requireEmployeeRole(request, ROLES);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const paging = offsetQuerySchema.safeParse(params);
  const query = sheetQuerySchema.safeParse(params);
  if (!paging.success) return validationError(paging.error);
  if (!query.success) return validationError(query.error);
  try {
    const data = await getSheet(await createServerSupabase(), {
      ...query.data,
      offset: offsetFor(paging.data.page, paging.data.pageSize),
      limit: paging.data.pageSize,
    });
    if (!data) return apiError("FORBIDDEN", "You can enter marks only for the subjects you teach.");
    return NextResponse.json({ data }, { headers });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the marks.");
  }
}

/**
 * PUT /api/v1/marks/sheet `{ batchId, examSubjectId, sectionId, reason, rows }`: idempotent
 * save (the offline queue sends the same body). Teacher: own subjects only; the exam must
 * be Open and the sheet not locked (Owner corrects locked marks with a reason).
 */
export async function PUT(request: NextRequest) {
  const auth = await requireEmployeeRole(request, ROLES);
  if (auth.response) return auth.response;
  const parsed = marksSaveSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    return NextResponse.json({ data: await saveMarks(auth.actor, parsed.data) }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
