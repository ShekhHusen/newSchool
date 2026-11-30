import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { moneyErrorResponse } from "@/modules/money/server/money";
import {
  REMINDER_USERS,
  outstandingQuerySchema,
  whatsappNumber,
  type ReminderStudent,
} from "@/modules/reminders/schemas";
import { read } from "@/modules/reminders/server/db";
import { NO_STORE, messageFor, reminderContext } from "@/modules/reminders/server/routes";

export const dynamic = "force-dynamic";

type Row = ReminderStudent & { student_id: string; guardian_phone: string | null };
type Outstanding = { as_of: string; total: number; total_due_paisa: number; rows: Row[] };

/**
 * GET /api/v1/collection-reminders?classId&sectionId&routeId&minRupees&monthsOverdue&q&page
 * (O, M, A): students who owe, as of today, server-paged; totals over the whole filter;
 * each row carries its own WhatsApp text and the last reminder.
 */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, REMINDER_USERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = outstandingQuerySchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  const filter = query.data;
  try {
    const [list, context] = await Promise.all([
      read<Outstanding>("outstanding_list", {
        p_class: filter.classId ?? null,
        p_section: filter.sectionId ?? null,
        p_route: filter.routeId ?? null,
        p_min_paisa: filter.minRupees === undefined ? null : filter.minRupees * 100,
        p_months_overdue: filter.monthsOverdue ?? null,
        p_q: filter.q || null,
        p_limit: paging.data.pageSize,
        p_offset: offsetFor(paging.data.page, paging.data.pageSize),
      }),
      reminderContext(),
    ]);
    const rows = list.rows.map((row) => ({
      ...row,
      message: messageFor(context, row),
      has_mobile: whatsappNumber(row.guardian_phone) !== null,
    }));
    return NextResponse.json(
      { data: { ...list, rows, template_custom: context.custom } },
      { headers: NO_STORE },
    );
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
