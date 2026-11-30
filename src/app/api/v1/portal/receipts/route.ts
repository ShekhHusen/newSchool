import type { NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { childQuerySchema } from "@/modules/portal/schemas";
import { portalRead } from "@/modules/portal/server/portal";

export const dynamic = "force-dynamic";

/** GET /api/v1/portal/receipts?studentId&page&pageSize (portal): receipts, server-paged. */
export async function GET(request: NextRequest) {
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = childQuerySchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  return portalRead(request, "portal_receipts", {
    p_student: query.data.studentId ?? null,
    p_limit: paging.data.pageSize,
    p_offset: offsetFor(paging.data.page, paging.data.pageSize),
  });
}
