import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import type { Role } from "@/lib/roles";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { previewQuerySchema } from "@/modules/new-year/schemas";
import { previewCopy } from "@/modules/new-year/server/new-year";

export const dynamic = "force-dynamic";
const STAFF: readonly Role[] = ["owner", "manager", "accountant"];

/** GET /api/v1/new-year/preview?fromId&toId&sections=a,b: counts a copy would add (own sections only). */
export async function GET(request: NextRequest) {
  const auth = await requireEmployeeRole(request, STAFF);
  if (auth.response) return auth.response;
  const query = previewQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  try {
    const data = await previewCopy(await createServerSupabase(), query.data);
    if (!data) return apiError("FORBIDDEN", "You cannot copy one of these parts.");
    return NextResponse.json({ data }, { headers: { "Cache-Control": "no-store" } });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
