import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { createServerSupabase } from "@/lib/supabase/server";
import { MANAGERS } from "@/modules/academics/server/route-factory";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { examListQuerySchema } from "@/modules/exams/schemas";
import { listExams, parseExamBody, saveExam } from "@/modules/exams/server/exams";

export const dynamic = "force-dynamic";
const headers = { "Cache-Control": "no-store" };

/** GET /api/v1/exams?page&pageSize&yearId&classId&kind (O, M; paged, D-047). */
export async function GET(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const paging = offsetQuerySchema.safeParse(params);
  const filters = examListQuerySchema.safeParse(params);
  if (!paging.success) return validationError(paging.error);
  if (!filters.success) return validationError(filters.error);
  try {
    const data = await listExams(await createServerSupabase(), {
      ...filters.data,
      offset: offsetFor(paging.data.page, paging.data.pageSize),
      limit: paging.data.pageSize,
    });
    return NextResponse.json({ data }, { headers });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the exams.");
  }
}

/**
 * POST /api/v1/exams (O, M): year, class, kind, terminal number, name, dates, weightage.
 * The class subjects with their marks and credit hours are copied into its Marks Setup.
 */
export async function POST(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  try {
    const parsed = await parseExamBody(
      await createServerSupabase(),
      auth.me.roles,
      await request.json().catch(() => null),
      true,
    );
    if (!parsed.ok) return parsed.response;
    const id = await saveExam(auth.actor, null, parsed.values);
    return NextResponse.json({ data: { id } }, { status: 201, headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
