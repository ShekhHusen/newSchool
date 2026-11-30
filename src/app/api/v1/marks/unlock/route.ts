import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import type { Role } from "@/lib/roles";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { unlockSchema } from "@/modules/marks/schemas";
import { unlockSheet } from "@/modules/marks/server/marks";

export const dynamic = "force-dynamic";
const ROLES: readonly Role[] = ["owner", "manager"];

/** POST /api/v1/marks/unlock `{ examSubjectId, sectionId, reason }` (O, M): reopen submitted marks. */
export async function POST(request: NextRequest) {
  const auth = await requireEmployeeRole(request, ROLES);
  if (auth.response) return auth.response;
  const parsed = unlockSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    await unlockSheet(auth.actor, parsed.data);
    return NextResponse.json(
      { data: { status: "open" } },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
