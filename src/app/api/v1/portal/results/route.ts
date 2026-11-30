import type { NextRequest } from "next/server";
import { z } from "zod";
import { validationError } from "@/lib/errors";
import { portalRead } from "@/modules/portal/server/portal";

export const dynamic = "force-dynamic";

/** GET /api/v1/portal/results?studentId (portal): published results of one own child. */
export async function GET(request: NextRequest) {
  const query = z
    .object({ studentId: z.uuid() })
    .safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  return portalRead(request, "portal_results", { p_student: query.data.studentId });
}
