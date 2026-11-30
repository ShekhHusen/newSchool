import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { SMS_SETTINGS_USERS, settingsBodySchema } from "@/modules/sms/schemas";
import { NO_STORE, read, smsErrorResponse, write } from "@/modules/sms/server/db";
import { publicSettings, saveArgs, type SettingsRow } from "@/modules/sms/server/settings";

export const dynamic = "force-dynamic";

/** GET /api/v1/integrations/sms (Owner): settings without the key ("Key saved ••xy"). */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, SMS_SETTINGS_USERS);
  if (auth.response) return auth.response;
  try {
    const row = await read<SettingsRow>("sms_settings_get");
    return NextResponse.json({ data: publicSettings(row) }, { headers: NO_STORE });
  } catch (cause) {
    return smsErrorResponse(cause);
  }
}

/**
 * PUT /api/v1/integrations/sms (Owner). A new `apiKey` is encrypted on the server before
 * it is stored; leaving it out keeps the saved key. The answer never holds the key.
 */
export async function PUT(request: NextRequest) {
  const auth = await requireRole(request, SMS_SETTINGS_USERS);
  if (auth.response) return auth.response;
  const body = settingsBodySchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const row = await write<SettingsRow>("sms_settings_save", saveArgs(body.data, auth.actor));
    return NextResponse.json({ data: publicSettings(row) }, { headers: NO_STORE });
  } catch (cause) {
    return smsErrorResponse(cause);
  }
}
