import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { idempotencyKeySchema } from "@/modules/money/schemas";
import { SMS_MESSAGE_USERS, announcementBodySchema } from "@/modules/sms/schemas";
import { allowMockSms, NO_STORE, smsErrorResponse, write } from "@/modules/sms/server/db";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/messages/announcements `{ audience, text }` + Idempotency-Key (O, M):
 * queues one SMS per number (siblings' shared number once, do-not-SMS skipped). The same
 * key returns the first result, so a double click never sends twice.
 */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, SMS_MESSAGE_USERS);
  if (auth.response) return auth.response;
  const key = idempotencyKeySchema.safeParse(request.headers.get("Idempotency-Key") ?? undefined);
  if (!key.success) return validationError(key.error);
  const body = announcementBodySchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await write("sms_announcement_send", {
      p_actor: auth.actor.userId,
      p_audience: body.data.audience,
      p_body: body.data.text,
      p_key: key.data,
      p_ip: auth.actor.ip,
      p_allow_mock: allowMockSms(),
    });
    return NextResponse.json({ data }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return smsErrorResponse(cause);
  }
}
