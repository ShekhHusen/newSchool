import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { SMS_MESSAGE_USERS, optOutBodySchema } from "@/modules/sms/schemas";
import { NO_STORE, read, smsErrorResponse, write } from "@/modules/sms/server/db";

export const dynamic = "force-dynamic";

/** GET /api/v1/sms/opt-outs?q&page (O, M): numbers that never get an SMS. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, SMS_MESSAGE_USERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const q = z.string().trim().max(20).optional().safeParse(params.q);
  const paging = offsetQuerySchema.safeParse(params);
  if (!q.success) return validationError(q.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("sms_opt_out_list", {
      p_q: q.data || null,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return smsErrorResponse(cause);
  }
}

/** POST /api/v1/sms/opt-outs `{ phone, note? }` (O, M): mark a number "do not SMS". */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, SMS_MESSAGE_USERS);
  if (auth.response) return auth.response;
  const body = optOutBodySchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await write("sms_opt_out_add", {
      p_actor: auth.actor.userId,
      p_phone: body.data.phone,
      p_note: body.data.note ?? null,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return smsErrorResponse(cause);
  }
}
