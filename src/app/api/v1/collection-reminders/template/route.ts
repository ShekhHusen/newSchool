import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { moneyErrorResponse } from "@/modules/money/server/money";
import { REMINDER_USERS, TEMPLATE_EDITORS, templateBodySchema } from "@/modules/reminders/schemas";
import { write } from "@/modules/reminders/server/db";
import { NO_STORE, reminderContext } from "@/modules/reminders/server/routes";

export const dynamic = "force-dynamic";

/** GET /api/v1/collection-reminders/template (O, M, A): the school's message template. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, REMINDER_USERS);
  if (auth.response) return auth.response;
  try {
    return NextResponse.json({ data: await reminderContext() }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}

/** PUT /api/v1/collection-reminders/template `{ template }` (O, A): empty = default; audited. */
export async function PUT(request: NextRequest) {
  const auth = await requireRole(request, TEMPLATE_EDITORS);
  if (auth.response) return auth.response;
  const body = templateBodySchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const template = await write<string>("reminder_template_save", {
      p_actor: auth.actor.userId,
      p_template: body.data.template,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { template } }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
