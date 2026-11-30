import { NextResponse } from "next/server";
import { apiError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireApiUser } from "@/modules/auth/server/guard";

export const dynamic = "force-dynamic";

/** GET /api/v1/audit-logs/options: actions and tables for the filters (Owner only). */
export async function GET() {
  const guard = await requireApiUser({ roles: ["owner"] });
  if (guard.response) return guard.response;
  const { data, error } = await (await createServerSupabase()).rpc("audit_filter_options");
  if (error || !data) return apiError("INTERNAL", "Could not load the filters.");
  return NextResponse.json({ data }, { headers: { "Cache-Control": "no-store" } });
}
