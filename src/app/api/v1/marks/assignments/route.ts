import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import type { Role } from "@/lib/roles";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { createServerSupabase } from "@/lib/supabase/server";
import { listAssignments } from "@/modules/marks/server/marks";

export const dynamic = "force-dynamic";
const ROLES: readonly Role[] = ["owner", "manager", "teacher"];

/** GET /api/v1/marks/assignments?page&pageSize: sheets the caller may enter (paged). */
export async function GET(request: NextRequest) {
  const auth = await requireEmployeeRole(request, ROLES);
  if (auth.response) return auth.response;
  const paging = offsetQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await listAssignments(await createServerSupabase(), {
      offset: offsetFor(paging.data.page, paging.data.pageSize),
      limit: paging.data.pageSize,
    });
    return NextResponse.json({ data }, { headers: { "Cache-Control": "no-store" } });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load your subjects.");
  }
}
