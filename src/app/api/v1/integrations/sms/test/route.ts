import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { idempotencyKeySchema } from "@/modules/money/schemas";
import { SMS_SETTINGS_USERS, testBodySchema } from "@/modules/sms/schemas";
import { allowMockSms, NO_STORE, smsErrorResponse, write } from "@/modules/sms/server/db";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/integrations/sms/test `{ to }` + Idempotency-Key (Owner): queues one test
 * message. At most 3 per 10 minutes per school (429). Refused while SMS is off.
 */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, SMS_SETTINGS_USERS);
  if (auth.response) return auth.response;
  const key = idempotencyKeySchema.safeParse(request.headers.get("Idempotency-Key") ?? undefined);
  if (!key.success) return validationError(key.error);
  const body = testBodySchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await write("sms_test_enqueue", {
      p_actor: auth.actor.userId,
      p_to: body.data.to,
      p_key: key.data,
      p_ip: auth.actor.ip,
      p_allow_mock: allowMockSms(),
    });
    return NextResponse.json({ data }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return smsErrorResponse(cause);
  }
}
