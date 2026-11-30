import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { LOOKUP_LIMIT } from "@/lib/paging";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, OFFICE } from "@/modules/attendance/server/db";

export const dynamic = "force-dynamic";

/** GET /api/v1/leave/employees?q (O, M, A): active employees to apply on behalf of. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, OFFICE);
  if (auth.response) return auth.response;
  const query = z
    .object({
      q: z
        .string()
        .trim()
        .max(100)
        .regex(/^[^,()%]*$/)
        .default(""),
    })
    .safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  let select = (await createServerSupabase())
    .from("employees")
    .select("id, code, full_name")
    .eq("status", "active")
    .is("deleted_at", null)
    .order("full_name")
    .limit(LOOKUP_LIMIT);
  if (query.data.q) {
    select = select.or(`full_name.ilike.%${query.data.q}%,code.ilike.${query.data.q}%`);
  }
  const { data, error } = await select;
  if (error) return apiError("INTERNAL", "Could not search.");
  const rows = (data ?? []).map((row) => ({
    value: row.id,
    label: `${row.code} · ${row.full_name}`,
  }));
  return NextResponse.json({ data: { rows } }, { headers: NO_STORE });
}
