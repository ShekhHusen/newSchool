import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, hostelErrorResponse, read } from "@/modules/hostel/server/db";
import { MESS_OFFICE, messStudentsQuerySchema } from "@/modules/mess/schemas";

export const dynamic = "force-dynamic";

/** GET /api/v1/mess-students?planId&q&page (O, M, A): students on a plan, paged, fee total. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MESS_OFFICE);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = messStudentsQuerySchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("mess_students", {
      p_plan: query.data.planId ?? null,
      p_q: query.data.q ?? null,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
