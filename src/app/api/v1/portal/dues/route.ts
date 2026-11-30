import type { NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { childQuerySchema } from "@/modules/portal/schemas";
import { portalRead } from "@/modules/portal/server/portal";

export const dynamic = "force-dynamic";

/** GET /api/v1/portal/dues?studentId (portal): balances from the ledger; no id = family. */
export async function GET(request: NextRequest) {
  const query = childQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  return portalRead(request, "portal_dues", { p_student: query.data.studentId ?? null });
}
