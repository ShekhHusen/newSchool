import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { idempotencyKeySchema } from "@/modules/money/schemas";
import { REMINDER_USERS, type ReminderStudent } from "@/modules/reminders/schemas";
import { messageFor, reminderContext } from "@/modules/reminders/server/routes";
import { reminderSmsBodySchema } from "@/modules/sms/schemas";
import { allowMockSms, NO_STORE, smsErrorResponse, write } from "@/modules/sms/server/db";

export const dynamic = "force-dynamic";

type Prepared = ReminderStudent & { student_id: string; guardian_phone: string | null };

/**
 * POST /api/v1/collection-reminders/sms `{ studentId }` + Idempotency-Key (O, M, A):
 * the database reads the amount due, the server fills the school's template from that
 * student's own row, and the database checks the amount again, queues the SMS and logs
 * the reminder (channel sms). Refused while SMS is off.
 */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, REMINDER_USERS);
  if (auth.response) return auth.response;
  const key = idempotencyKeySchema.safeParse(request.headers.get("Idempotency-Key") ?? undefined);
  if (!key.success) return validationError(key.error);
  const body = reminderSmsBodySchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const student = await write<Prepared>("reminder_sms_prepare", {
      p_actor: auth.actor.userId,
      p_student: body.data.studentId,
      p_allow_mock: allowMockSms(),
    });
    const text = messageFor(await reminderContext(), student);
    const data = await write("reminder_sms_enqueue", {
      p_actor: auth.actor.userId,
      p_student: body.data.studentId,
      p_text: text,
      p_amount_paisa: student.due_paisa,
      p_key: key.data,
      p_ip: auth.actor.ip,
      p_allow_mock: allowMockSms(),
    });
    return NextResponse.json({ data }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return smsErrorResponse(cause);
  }
}
