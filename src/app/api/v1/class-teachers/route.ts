import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { classTeacherSchema } from "@/modules/academics/schemas";
import { setClassTeacher } from "@/modules/academics/server/academics";
import { MANAGERS } from "@/modules/academics/server/route-factory";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";

export const dynamic = "force-dynamic";

/** PUT /api/v1/class-teachers `{ sectionId, teacherEmployeeId | null }` for the current year (O, M). */
export async function PUT(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const parsed = classTeacherSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    await setClassTeacher(auth.actor, parsed.data.sectionId, parsed.data.teacherEmployeeId);
    return NextResponse.json(
      { data: { saved: true } },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
