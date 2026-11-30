import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { CUTOVER_USERS, datesSchema } from "@/modules/cutover/schemas";
import { NO_STORE, hostelErrorResponse, read, write } from "@/modules/hostel/server/db";

export const dynamic = "force-dynamic";

/** GET /api/v1/cutover (Owner, Accountant): every go-live check with ok / warn / fail. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, CUTOVER_USERS);
  if (auth.response) return auth.response;
  try {
    return NextResponse.json({ data: await read("cutover_readiness") }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}

/** PUT /api/v1/cutover `{ cutoffDate, goLiveDate }` (Owner, Accountant): audited. */
export async function PUT(request: NextRequest) {
  const auth = await requireRole(request, CUTOVER_USERS);
  if (auth.response) return auth.response;
  const body = datesSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    await write("cutover_save", {
      p_actor: auth.actor.userId,
      p_cutoff: body.data.cutoffDate,
      p_go_live: body.data.goLiveDate,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { saved: true } }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
