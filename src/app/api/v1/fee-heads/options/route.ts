import { NextResponse, type NextRequest } from "next/server";
import { apiError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_VIEWERS } from "@/modules/money-setup/server/route-factory";

export const dynamic = "force-dynamic";

/** GET /api/v1/fee-heads/options: active fee heads for pick lists (O, M, A; at most 200). */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_VIEWERS);
  if (auth.response) return auth.response;
  // fee_heads is not in the generated types yet (see masters.ts).
  const client =
    (await createServerSupabase()) as unknown as import("@supabase/supabase-js").SupabaseClient;
  const { data, error } = await client
    .from("fee_heads")
    .select("id, name")
    .eq("is_active", true)
    .order("display_order")
    .order("name")
    .limit(200);
  if (error) return apiError("INTERNAL", "Could not load the fee heads.");
  const rows = ((data ?? []) as { id: string; name: string }[]).map((row) => ({
    value: row.id,
    label: row.name,
  }));
  return NextResponse.json({ data: { rows } }, { headers: { "Cache-Control": "no-store" } });
}
