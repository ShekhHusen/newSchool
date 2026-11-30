import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_VIEWERS } from "@/modules/money-setup/server/route-factory";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/students/:id/fee-plan?month=1..12 (O, M, A): the effective plan for the BS
 * month of the current academic year (class default, own line, concessions), plus the
 * student's own plan lines and concessions.
 */
export async function GET(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requireRole(request, MONEY_VIEWERS);
  if (auth.response) return auth.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This student was not found.");
  const query = z
    .object({ month: z.coerce.number().int().min(1).max(12) })
    .safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  const { data, error } = await (
    await createServerSupabase()
  ).rpc("student_fee_plan", {
    p_student: id.data,
    p_month: query.data.month,
  });
  if (error) return apiError("INTERNAL", "Could not load the fee plan.");
  if (!data) return apiError("NOT_FOUND", "This student was not found.");
  return NextResponse.json({ data }, { headers: { "Cache-Control": "no-store" } });
}
