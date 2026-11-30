import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { MANAGERS } from "@/modules/academics/server/route-factory";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { createServerSupabase } from "@/lib/supabase/server";
import { rollListQuerySchema, rollSetSchema } from "@/modules/exams/numbers";
import { listRolls, setRoll } from "@/modules/exams/server/numbers";

export const dynamic = "force-dynamic";
const headers = { "Cache-Control": "no-store" };

/** GET /api/v1/roll-numbers?yearId&classId&sectionId&page&pageSize (O, M; paged, D-047). */
export async function GET(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const paging = offsetQuerySchema.safeParse(params);
  const filters = rollListQuerySchema.safeParse(params);
  if (!paging.success) return validationError(paging.error);
  if (!filters.success) return validationError(filters.error);
  try {
    const data = await listRolls(await createServerSupabase(), {
      ...filters.data,
      offset: offsetFor(paging.data.page, paging.data.pageSize),
      limit: paging.data.pageSize,
    });
    return NextResponse.json({ data }, { headers });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the roll numbers.");
  }
}

/** PUT /api/v1/roll-numbers `{ yearId, studentId, rollNo }` (O, M): one roll; null clears it. */
export async function PUT(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const parsed = rollSetSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    await setRoll(auth.actor, parsed.data);
    return NextResponse.json({ data: { saved: true } }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
