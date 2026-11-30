import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { tcDues } from "@/modules/certificates/server/certificates";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { MANAGERS, headers } from "@/modules/results/server/route-helpers";

export const dynamic = "force-dynamic";

/** GET /api/v1/certificates/tc/dues?studentId (O, M): outstanding dues in paisa for the TC form. */
export async function GET(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const query = z
    .object({ studentId: z.uuid() })
    .safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  try {
    const dues = await tcDues(await createServerSupabase(), query.data.studentId);
    if (dues === null) return apiError("NOT_FOUND", "This student was not found.");
    return NextResponse.json({ data: { duesPaisa: dues } }, { headers });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the dues.");
  }
}
