import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { tcExtraSchema } from "@/modules/certificates/schemas";
import { issueTc, parseCertificateFields } from "@/modules/certificates/server/certificates";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { OWNER, headers } from "@/modules/results/server/route-helpers";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/certificates/tc `{ student_id, issued_on, date_of_leaving, reason, confirm, ... }`
 * (Owner only): the typed confirmation must be the student number; the student becomes inactive.
 */
export async function POST(request: NextRequest) {
  const auth = await requireEmployeeRole(request, OWNER);
  if (auth.response) return auth.response;
  const body = ((await request.json().catch(() => null)) ?? {}) as Record<string, unknown>;
  const extra = tcExtraSchema.safeParse(body);
  if (!extra.success) return validationError(extra.error);
  try {
    const fields = await parseCertificateFields(await createServerSupabase(), auth.me.roles, body, [
      "student_id",
      "date_of_leaving",
      "reason",
      "confirm",
      "issue_anyway",
    ]);
    if (!fields.ok) return fields.response;
    const id = await issueTc(auth.actor, extra.data, fields.values);
    return NextResponse.json({ data: { id } }, { status: 201, headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
