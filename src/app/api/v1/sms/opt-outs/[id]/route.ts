import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { SMS_MESSAGE_USERS } from "@/modules/sms/schemas";
import { NO_STORE, smsErrorResponse, write } from "@/modules/sms/server/db";

export const dynamic = "force-dynamic";

/** DELETE /api/v1/sms/opt-outs/:id (O, M): the number gets SMS again (kept as history). */
export async function DELETE(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requireRole(request, SMS_MESSAGE_USERS);
  if (auth.response) return auth.response;
  const { id } = await context.params;
  if (!z.uuid().safeParse(id).success) return apiError("NOT_FOUND", "This number was not found.");
  try {
    const data = await write("sms_opt_out_remove", {
      p_actor: auth.actor.userId,
      p_id: id,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return smsErrorResponse(cause);
  }
}
