import { NextResponse, type NextRequest } from "next/server";
import { cronRequestAuthorized } from "@/lib/cron-auth";
import { apiError } from "@/lib/errors";
import { NO_STORE } from "@/modules/sms/server/db";
import { runSmsWorker } from "@/modules/sms/server/worker";

export const dynamic = "force-dynamic";
// D-158: the worker stops starting sends after 60 s (WORKER_DEADLINE_MS), well inside this.
export const maxDuration = 90;

/**
 * The scheduled job (every minute) that sends the queue of every school. No user session.
 * GET with `Authorization: Bearer <CRON_SECRET>` (Vercel Cron) or POST with
 * `X-Cron-Secret: <SMS_CRON_SECRET>` (external cron, VPS timer, GitHub fallback). D-158.
 */
async function run(request: NextRequest) {
  if (!cronRequestAuthorized(request, "SMS_CRON_SECRET")) {
    return apiError("UNAUTHENTICATED", "Not allowed.");
  }
  try {
    const data = await runSmsWorker({ limit: 100 });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    console.error("sms worker failed");
    return apiError("INTERNAL", "The SMS worker could not run. Try again.");
  }
}

export const GET = run;
export const POST = run;
