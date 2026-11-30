import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, hostelErrorResponse, write } from "@/modules/hostel/server/db";
import { PARALLEL_REVIEWERS, reviewSchema } from "@/modules/parallel-run/schemas";

export const dynamic = "force-dynamic";

/**
 * PUT /api/v1/parallel-run/review `{ day, reviewed }` (Owner only; others 403): marks a day of
 * the parallel run reviewed, or takes the mark back. Audited (D-149).
 */
export async function PUT(request: NextRequest) {
  const auth = await requireRole(request, PARALLEL_REVIEWERS);
  if (auth.response) return auth.response;
  const body = reviewSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await write("parallel_run_review", {
      p_actor: auth.actor.userId,
      p_day: body.data.day,
      p_reviewed: body.data.reviewed,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
