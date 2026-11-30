import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, hostelErrorResponse, read } from "@/modules/hostel/server/db";
import { PARALLEL_READERS, daysQuerySchema } from "@/modules/parallel-run/schemas";

export const dynamic = "force-dynamic";

/** GET /api/v1/parallel-run/days?from&to&page&pageSize (Owner, Manager, Accountant): days of a range, paged. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, PARALLEL_READERS);
  if (auth.response) return auth.response;
  const query = daysQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  const { from, to, page, pageSize } = query.data;
  try {
    const data = await read("parallel_run_days", {
      p_from: from,
      p_to: to,
      p_limit: pageSize,
      p_offset: (page - 1) * pageSize,
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
