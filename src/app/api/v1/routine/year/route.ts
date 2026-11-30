import { NextResponse } from "next/server";
import { apiError } from "@/lib/errors";
import { todayAd } from "@/lib/dates-bs";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireApiUser } from "@/modules/auth/server/guard";
import { headers } from "@/modules/results/server/route-helpers";
import { routineYearChoice } from "@/modules/routine/server/routine";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/routine/year (all users, own school by RLS): the year the Routine page opens
 * on. This year when it has a routine entry; last year when only last year has one
 * (D-039 until New-Year Setup copies it; D-163). Viewing only.
 */
export async function GET() {
  const guard = await requireApiUser();
  if (guard.response) return guard.response;
  try {
    const data = await routineYearChoice(await createServerSupabase(), todayAd());
    return NextResponse.json({ data }, { headers });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the routine year.");
  }
}
