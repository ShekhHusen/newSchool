import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { MANAGERS } from "@/modules/academics/server/route-factory";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { saveSymbolPattern } from "@/modules/exams/server/exams";
import { getGradingConfig } from "@/modules/grading/server/grading";
import { symbolPatternSchema } from "@/modules/grading/symbol";

export const dynamic = "force-dynamic";

/** PUT /api/v1/grading/symbol-pattern `{ pattern }` (O, M): symbol number tokens (D-107). */
export async function PUT(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const parsed = z
    .object({ pattern: symbolPatternSchema })
    .safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    await saveSymbolPattern(auth.actor, parsed.data.pattern);
    return NextResponse.json(
      { data: await getGradingConfig(await createServerSupabase()) },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
