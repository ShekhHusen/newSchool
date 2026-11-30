import { NextResponse, type NextRequest } from "next/server";
import { cronRequestAuthorized } from "@/lib/cron-auth";
import { apiError } from "@/lib/errors";
import { runDailyMaintenance } from "@/modules/maintenance/server/daily";

export const dynamic = "force-dynamic";
export const maxDuration = 60;

/**
 * The daily job (D-154): login attempts after 90 days, ended login locks after 24 hours
 * (never an active lock), audit sign-in rows after 2 years and health reads after 3
 * (nothing else), expired portal codes / sessions after 24 hours and portal attempts after
 * 90 days. No user session: GET with `Authorization: Bearer <CRON_SECRET>` (Vercel Cron)
 * or POST with `X-Cron-Secret: <MAINTENANCE_CRON_SECRET>` (external cron, VPS). D-158.
 */
async function run(request: NextRequest) {
  if (!cronRequestAuthorized(request, "MAINTENANCE_CRON_SECRET")) {
    return apiError("UNAUTHENTICATED", "Not allowed.");
  }
  try {
    const data = await runDailyMaintenance();
    console.info("daily maintenance", data);
    return NextResponse.json({ data }, { headers: { "Cache-Control": "no-store" } });
  } catch (cause) {
    console.error("daily maintenance failed", cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Daily maintenance could not run. Try again.");
  }
}

export const GET = run;
export const POST = run;
