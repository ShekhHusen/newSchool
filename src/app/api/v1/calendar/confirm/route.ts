import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, hostelErrorResponse, write } from "@/modules/hostel/server/db";

export const dynamic = "force-dynamic";

const confirmSchema = z.object({ year: z.number().int().min(2000).max(2200) });

/**
 * POST /api/v1/calendar/confirm `{ year }` (Owner only; others 403): "I checked BS <year>
 * month lengths against the official calendar". Saves who and when with the 12 lengths and
 * audits it; the year is then no longer provisional for this school (D-150).
 */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, ["owner"]);
  if (auth.response) return auth.response;
  const body = confirmSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await write("bs_year_confirm", { p_actor: auth.actor.userId, p_year: body.data.year, p_ip: auth.actor.ip });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
