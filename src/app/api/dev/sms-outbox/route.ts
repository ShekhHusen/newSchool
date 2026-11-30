import { NextResponse, type NextRequest } from "next/server";
import { apiError } from "@/lib/errors";
import { isDevelopment } from "@/lib/dev-only";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, read, smsErrorResponse } from "@/modules/sms/server/db";

export const dynamic = "force-dynamic";

/** GET /api/dev/sms-outbox (Owner, development only): what the MOCK provider "sent". */
export async function GET(request: NextRequest) {
  if (!isDevelopment()) return apiError("NOT_FOUND", "Not found.");
  const auth = await requireRole(request, ["owner"]);
  if (auth.response) return auth.response;
  try {
    const data = await read("sms_mock_outbox_list", { p_limit: 50 });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return smsErrorResponse(cause);
  }
}
