import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { MANAGERS } from "@/modules/academics/server/route-factory";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";

export const dynamic = "force-dynamic";

/** GET /api/v1/employees/lookup?q=: active employees for teacher pick lists (O, M; max 20). */
export async function GET(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const query = z
    .object({ q: z.string().trim().max(100).default("") })
    .safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  const { data, error } = await (
    await createServerSupabase()
  ).rpc("employee_lookup", {
    p_q: query.data.q || null,
  });
  if (error) return apiError("INTERNAL", "Could not search.");
  return NextResponse.json(
    { data: { rows: data ?? [] } },
    { headers: { "Cache-Control": "no-store" } },
  );
}
