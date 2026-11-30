import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { createServerSupabase } from "@/lib/supabase/server";
import { listQuerySchema } from "@/modules/academics/schemas";
import { listAcademic } from "@/modules/academics/server/academics";
import { createHandler } from "@/modules/academics/server/route-factory";
import { requireApiUser } from "@/modules/auth/server/guard";

export const dynamic = "force-dynamic";

/** GET /api/v1/subjects?page&pageSize&q&archived (all signed-in users; paged, D-047). */
export async function GET(request: NextRequest) {
  const guard = await requireApiUser();
  if (guard.response) return guard.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const paging = offsetQuerySchema.safeParse(params);
  const filters = listQuerySchema.safeParse(params);
  if (!paging.success) return validationError(paging.error);
  if (!filters.success) return validationError(filters.error);
  try {
    const data = await listAcademic(await createServerSupabase(), "subjects", {
      q: filters.data.q,
      archived: filters.data.archived === "1",
      offset: offsetFor(paging.data.page, paging.data.pageSize),
      limit: paging.data.pageSize,
    });
    return NextResponse.json({ data }, { headers: { "Cache-Control": "no-store" } });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the subjects.");
  }
}

/** POST /api/v1/subjects (O, M). */
export const POST = createHandler("subjects");
