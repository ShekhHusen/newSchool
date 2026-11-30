import { NextResponse, type NextRequest } from "next/server";
import { apiError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { SMS_SETTINGS_USERS } from "@/modules/sms/schemas";
import { NO_STORE } from "@/modules/sms/server/db";
import { runSmsWorker } from "@/modules/sms/server/worker";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/sms/process (Owner): "Process queue now" for the Owner's own school only,
 * for a PC without the scheduled job. Same caps, leases and retries as the worker.
 */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, SMS_SETTINGS_USERS);
  if (auth.response) return auth.response;
  try {
    const data = await runSmsWorker({ school: auth.actor.schoolId, limit: 50 });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    console.error("sms process failed");
    return apiError("INTERNAL", "The queue could not be processed. Try again.");
  }
}
