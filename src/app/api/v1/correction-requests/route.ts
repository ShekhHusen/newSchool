import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_READERS, NO_STORE, read } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";
const statusSchema = z.object({
  status: z.enum(["pending", "approved", "rejected"]).default("pending"),
});

/** GET /api/v1/correction-requests?status&page (O, M, A): reversals and adjustments waiting for the Owner. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const status = statusSchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!status.success) return validationError(status.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("list_correction_requests", {
      p_status: status.data.status,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the requests.");
  }
}
