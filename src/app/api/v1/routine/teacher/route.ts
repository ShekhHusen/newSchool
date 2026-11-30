import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireApiUser } from "@/modules/auth/server/guard";
import { headers } from "@/modules/results/server/route-helpers";
import { teacherWeekQuerySchema } from "@/modules/routine/schemas";
import { teacherWeek } from "@/modules/routine/server/routine";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/routine/teacher?yearId&teacherId (C2): one teacher's week. Owner and
 * Manager pick any teacher; everyone else gets only their own linked employee (the
 * database checks it; another id returns nothing).
 */
export async function GET(request: NextRequest) {
  const guard = await requireApiUser();
  if (guard.response) return guard.response;
  const query = teacherWeekQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  try {
    const data = await teacherWeek(await createServerSupabase(), query.data);
    if (!data)
      return apiError(
        "NOT_FOUND",
        "No routine for this teacher. Your login may not be linked to an employee.",
      );
    return NextResponse.json({ data }, { headers });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the routine.");
  }
}
