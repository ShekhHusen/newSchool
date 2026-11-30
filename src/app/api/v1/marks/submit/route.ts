import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import type { Role } from "@/lib/roles";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { sheetActionSchema } from "@/modules/marks/schemas";
import { submitSheet } from "@/modules/marks/server/marks";

export const dynamic = "force-dynamic";
const ROLES: readonly Role[] = ["owner", "manager", "teacher"];

/** POST /api/v1/marks/submit `{ examSubjectId, sectionId }`: send for verification (locks). */
export async function POST(request: NextRequest) {
  const auth = await requireEmployeeRole(request, ROLES);
  if (auth.response) return auth.response;
  const parsed = sheetActionSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    await submitSheet(auth.actor, parsed.data);
    return NextResponse.json(
      { data: { status: "submitted" } },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
