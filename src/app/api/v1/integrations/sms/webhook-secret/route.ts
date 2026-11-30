import { randomBytes } from "node:crypto";
import { NextResponse, type NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { SMS_SETTINGS_USERS } from "@/modules/sms/schemas";
import { NO_STORE, smsErrorResponse, write } from "@/modules/sms/server/db";
import { sealSecret, webhookContext } from "@/modules/sms/server/secret-box";
import { publicSettings, type SettingsRow } from "@/modules/sms/server/settings";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/integrations/sms/webhook-secret (Owner): makes a new delivery-report
 * secret. It is shown ONCE in this answer (to give to the provider) and stored only
 * encrypted; later reads say only "secret saved". The old secret stops working.
 */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, SMS_SETTINGS_USERS);
  if (auth.response) return auth.response;
  try {
    const secret = randomBytes(24).toString("base64url");
    const row = await write<SettingsRow>("sms_webhook_secret_set", {
      p_actor: auth.actor.userId,
      p_secret_enc: sealSecret(secret, webhookContext(auth.actor.schoolId)),
      p_ip: auth.actor.ip,
    });
    return NextResponse.json(
      { data: { settings: publicSettings(row), secretShownOnce: secret } },
      { status: 201, headers: NO_STORE },
    );
  } catch (cause) {
    return smsErrorResponse(cause);
  }
}
