import { NextResponse, type NextRequest } from "next/server";
import { todayAd } from "@/lib/dates-bs";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { SMS_MESSAGE_USERS, historyQuerySchema } from "@/modules/sms/schemas";
import { NO_STORE, read, smsErrorResponse } from "@/modules/sms/server/db";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/outbound-messages?from&to&status&purpose&q&page (O, M): message history,
 * newest first, server-paged, counts per status; an OTP's text is never returned.
 */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, SMS_MESSAGE_USERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = historyQuerySchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("sms_message_list", {
      p_from: query.data.from ?? todayAd(),
      p_to: query.data.to ?? todayAd(),
      p_status: query.data.status ?? null,
      p_purpose: query.data.purpose ?? null,
      p_q: query.data.q || null,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return smsErrorResponse(cause);
  }
}
