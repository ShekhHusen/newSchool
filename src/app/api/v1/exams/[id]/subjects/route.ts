import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { createServerSupabase } from "@/lib/supabase/server";
import { MANAGERS } from "@/modules/academics/server/route-factory";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { examSubjects } from "@/modules/exams/server/exams";

export const dynamic = "force-dynamic";

/** GET /api/v1/exams/:id/subjects?page&pageSize: the Marks Setup rows (O, M; paged). */
export async function GET(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This exam was not found.");
  const paging = offsetQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await examSubjects(await createServerSupabase(), id.data, {
      offset: offsetFor(paging.data.page, paging.data.pageSize),
      limit: paging.data.pageSize,
    });
    return NextResponse.json({ data }, { headers: { "Cache-Control": "no-store" } });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the Marks Setup.");
  }
}
