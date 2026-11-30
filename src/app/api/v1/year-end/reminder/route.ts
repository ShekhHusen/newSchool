import { NextResponse } from "next/server";
import { apiError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireApiUser } from "@/modules/auth/server/guard";

export const dynamic = "force-dynamic";

/** GET /api/v1/year-end/reminder: the year-end reminder for O/M/A, or null (D-041). */
export async function GET() {
  const guard = await requireApiUser();
  if (guard.response) return guard.response;
  const { data, error } = await (await createServerSupabase()).rpc("year_end_reminder");
  if (error) return apiError("INTERNAL", "Could not load the reminder.");
  return NextResponse.json({ data: data ?? null }, { headers: { "Cache-Control": "no-store" } });
}
