import type { NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { portalRead } from "@/modules/portal/server/portal";

export const dynamic = "force-dynamic";

/** GET /api/v1/portal/results/:id?studentId (portal): marksheet from the published snapshot. */
export async function GET(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const { id } = await context.params;
  if (!z.uuid().safeParse(id).success) return apiError("NOT_FOUND", "This was not found.");
  const query = z
    .object({ studentId: z.uuid() })
    .safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  return portalRead(request, "portal_marksheet", {
    p_student: query.data.studentId,
    p_publication: id,
  });
}
