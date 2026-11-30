import { NextResponse, type NextRequest } from "next/server";
import { createServerSupabase } from "@/lib/supabase/server";
import { MANAGERS } from "@/modules/academics/server/route-factory";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { getGradingConfig, resetBands } from "@/modules/grading/server/grading";

export const dynamic = "force-dynamic";

/** POST /api/v1/grading/reset-bands (O, M): back to the default bands of GRADING §2. */
export async function POST(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  try {
    await resetBands(auth.actor);
    return NextResponse.json(
      { data: await getGradingConfig(await createServerSupabase()) },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
