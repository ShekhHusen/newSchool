import { NextResponse } from "next/server";
import { apiError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireApiUser } from "@/modules/auth/server/guard";
import { listYears } from "@/modules/organization/server/years";

export const dynamic = "force-dynamic";

/** GET /api/v1/academic-years: the school's academic years, newest first (all signed-in users). */
export async function GET() {
  const guard = await requireApiUser();
  if (guard.response) return guard.response;
  try {
    const rows = await listYears(await createServerSupabase(), "academic");
    return NextResponse.json({ data: { rows } }, { headers: { "Cache-Control": "no-store" } });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the years.");
  }
}
