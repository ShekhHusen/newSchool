import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { LOOKUP_LIMIT } from "@/lib/paging";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireApiUser } from "@/modules/auth/server/guard";
import type { AccountList } from "@/modules/accounts/schemas";

export const dynamic = "force-dynamic";

/** GET /api/v1/users/lookup?q=: async select of the school's users (Owner only, max 20). */
export async function GET(request: NextRequest) {
  const guard = await requireApiUser({ roles: ["owner"] });
  if (guard.response) return guard.response;
  const query = z
    .object({ q: z.string().trim().max(100).default("") })
    .safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  const { data, error } = await (
    await createServerSupabase()
  ).rpc("list_accounts", {
    p_q: query.data.q || null,
    p_limit: LOOKUP_LIMIT,
    p_offset: 0,
  });
  if (error || !data) return apiError("INTERNAL", "Could not search.");
  const rows = (data as AccountList).rows.map((row) => ({
    value: row.userId,
    label: `${row.fullName} (${row.username})`,
  }));
  return NextResponse.json({ data: { rows } }, { headers: { "Cache-Control": "no-store" } });
}
