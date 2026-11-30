import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { todayAd } from "@/lib/dates-bs";
import { requireRole } from "@/modules/auth/server/require-role";
import { moneyErrorResponse } from "@/modules/money/server/money";
import {
  REMINDER_USERS,
  logBodySchema,
  logQuerySchema,
  whatsappLink,
  type ReminderStudent,
} from "@/modules/reminders/schemas";
import { read, write } from "@/modules/reminders/server/db";
import { NO_STORE, messageFor, reminderContext } from "@/modules/reminders/server/routes";

export const dynamic = "force-dynamic";

type Logged = ReminderStudent & {
  id: string;
  reminded_at: string;
  amount_paisa: number;
  guardian_phone: string | null;
};

/** GET /api/v1/collection-reminders/log?from&to&q&page (O, M, A): who reminded whom, when, for how much. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, REMINDER_USERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = logQuerySchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("reminder_log_list", {
      p_from: query.data.from ?? todayAd(),
      p_to: query.data.to ?? todayAd(),
      p_q: query.data.q || null,
      p_student: null,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}

/**
 * POST /api/v1/collection-reminders/log `{ studentId, channel: whatsapp|copy }` (O, M, A):
 * records the reminder with the amount the database reads now, and answers that
 * student's message and wa.me link (the browser opens it; nothing is sent from here).
 */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, REMINDER_USERS);
  if (auth.response) return auth.response;
  const body = logBodySchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const logged = await write<Logged>("reminder_log_add", {
      p_actor: auth.actor.userId,
      p_student: body.data.studentId,
      p_channel: body.data.channel,
      p_ip: auth.actor.ip,
    });
    const context = await reminderContext();
    const message = messageFor(context, logged);
    return NextResponse.json(
      {
        data: {
          id: logged.id,
          remindedAt: logged.reminded_at,
          amountPaisa: logged.amount_paisa,
          message,
          whatsappLink: whatsappLink(logged.guardian_phone, message),
        },
      },
      { status: 201, headers: NO_STORE },
    );
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
