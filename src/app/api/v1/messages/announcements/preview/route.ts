import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { SMS_MESSAGE_USERS, audienceSchema } from "@/modules/sms/schemas";
import { NO_STORE, read, smsErrorResponse } from "@/modules/sms/server/db";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/messages/announcements/preview?kind&classId&sectionId (O, M): how many
 * people, numbers (each once), opted out, without a mobile, and how many get the SMS.
 */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, SMS_MESSAGE_USERS);
  if (auth.response) return auth.response;
  const audience = audienceSchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!audience.success) return validationError(audience.error);
  try {
    const data = await read("sms_announcement_preview", { p_audience: audience.data });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return smsErrorResponse(cause);
  }
}
