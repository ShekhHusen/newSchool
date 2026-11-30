import { NextResponse, type NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import {
  SMS_DISABLED_MESSAGE,
  SMS_MOCK_BLOCKED_MESSAGE,
  SMS_STATUS_USERS,
} from "@/modules/sms/schemas";
import { allowMockSms, NO_STORE, read, smsErrorResponse } from "@/modules/sms/server/db";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/sms/status (O, M, A): is SMS on? Buttons are disabled with the message when not;
 * on the live app a Mock provider counts as off (D-132).
 */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, SMS_STATUS_USERS);
  if (auth.response) return auth.response;
  try {
    const status = await read<{ enabled: boolean; provider: string; mock_blocked: boolean }>(
      "sms_status",
      { p_allow_mock: allowMockSms() },
    );
    return NextResponse.json(
      {
        data: {
          enabled: status.enabled,
          provider: status.provider,
          mockBlocked: status.mock_blocked,
          message: status.enabled
            ? null
            : status.mock_blocked
              ? SMS_MOCK_BLOCKED_MESSAGE
              : SMS_DISABLED_MESSAGE,
        },
      },
      { headers: NO_STORE },
    );
  } catch (cause) {
    return smsErrorResponse(cause);
  }
}
