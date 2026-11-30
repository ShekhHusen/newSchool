import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { portalSettingsSchema } from "@/modules/portal/schemas";
import { allowMockSms, NO_STORE, read, smsErrorResponse, write } from "@/modules/sms/server/db";

export const dynamic = "force-dynamic";

const OWNER = ["owner"] as const;

/** GET /api/v1/portal-settings (Owner): portal on/off, code, parts, login counts. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, OWNER);
  if (auth.response) return auth.response;
  try {
    const [settings, sms] = await Promise.all([
      read<Record<string, unknown>>("portal_settings_get"),
      read<{ enabled: boolean; mock_blocked: boolean }>("sms_status", {
        p_allow_mock: allowMockSms(),
      }),
    ]);
    // T5.4 / D-132: on the live app the MOCK provider never sends, so SMS counts as off.
    return NextResponse.json(
      { data: { ...settings, sms_enabled: sms.enabled, mock_blocked: sms.mock_blocked } },
      { headers: NO_STORE },
    );
  } catch (cause) {
    return smsErrorResponse(cause);
  }
}

/** PUT /api/v1/portal-settings (Owner): save; audited. */
export async function PUT(request: NextRequest) {
  const auth = await requireRole(request, OWNER);
  if (auth.response) return auth.response;
  const body = portalSettingsSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await write("portal_settings_save", {
      p_actor: auth.actor.userId,
      p_settings: {
        enabled: body.data.enabled,
        school_code: body.data.schoolCode,
        show_attendance: body.data.showAttendance,
        show_dues: body.data.showDues,
        show_results: body.data.showResults,
        session_minutes: body.data.sessionMinutes,
      },
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return smsErrorResponse(cause);
  }
}
