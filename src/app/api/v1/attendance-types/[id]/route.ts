import { NextResponse, type NextRequest } from "next/server";
import { apiError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, TYPE_EDITORS, errorResponse, write } from "@/modules/attendance/server/db";
import { uuidSchema } from "@/modules/attendance/schemas";
import { configuredValues } from "@/modules/purchasing/server/configured";

export const dynamic = "force-dynamic";

/** PATCH /api/v1/attendance-types/:id (O, A): only the sent fields; system types guarded. */
export async function PATCH(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requireRole(request, TYPE_EDITORS);
  if (auth.response) return auth.response;
  const id = uuidSchema.safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This attendance type was not found.");
  const body = await configuredValues(
    "attendance_types",
    auth.me.roles,
    await request.json().catch(() => null),
    true,
  );
  if (body.response) return body.response;
  try {
    await write("attendance_type_save", {
      p_actor: auth.actor.userId,
      p_id: id.data,
      p_values: body.values,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { id: id.data } }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}
