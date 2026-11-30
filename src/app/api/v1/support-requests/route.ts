import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, hostelErrorResponse, read, write } from "@/modules/hostel/server/db";
import { listQuerySchema, reportSchema } from "@/modules/support/schemas";

export const dynamic = "force-dynamic";

/** GET /api/v1/support-requests?status&page&pageSize: the Owner sees all, others their own. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request);
  if (auth.response) return auth.response;
  const query = listQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  const { status, page, pageSize } = query.data;
  try {
    const data = await read("support_request_list", {
      p_status: status === "all" ? null : status,
      p_limit: pageSize,
      p_offset: (page - 1) * pageSize,
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}

/** POST /api/v1/support-requests `{ summary, details?, urgency, page? }`: anyone signed in. */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request);
  if (auth.response) return auth.response;
  const body = reportSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await write("support_request_create", {
      p_actor: auth.actor.userId,
      p_page: body.data.page ?? null,
      p_summary: body.data.summary,
      p_details: body.data.details || null,
      p_urgency: body.data.urgency,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
