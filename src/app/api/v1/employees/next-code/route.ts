import { NextResponse, type NextRequest } from "next/server";
import { createServerSupabase } from "@/lib/supabase/server";
import { nextEmployeeCode } from "@/modules/employees/server/employees";
import { EDITORS, requireEmployeeRole } from "@/modules/employees/server/route-helpers";

export const dynamic = "force-dynamic";

/** GET /api/v1/employees/next-code: suggested code for a new employee (O, M). */
export async function GET(request: NextRequest) {
  const auth = await requireEmployeeRole(request, EDITORS);
  if (auth.response) return auth.response;
  const code = await nextEmployeeCode(await createServerSupabase());
  return NextResponse.json({ data: { code } }, { headers: { "Cache-Control": "no-store" } });
}
